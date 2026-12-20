{
	description = "Explicit pathname expansion backed by globlike";

	inputs = {
		nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
		elm-nixpkgs.url = "github:NixOS/nixpkgs/2786a2a72088ecf32aea5b3ec52099e6a7cff78f";
		zig-overlay = {
			url = "github:mitchellh/zig-overlay/5b4b89d060609b448df810bc55f04d003089237a";
			inputs.nixpkgs.follows = "nixpkgs";
		};
	};

	outputs = { self, nixpkgs, elm-nixpkgs, zig-overlay }:
		let
			systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
			buildRevision = if self ? rev && self ? revCount then "r${toString self.revCount}-${builtins.substring 0 6 self.rev}" else "unavailable";
			forAllSystems = function: nixpkgs.lib.genAttrs systems (system: function system);
			products = system:
				let
					pkgs = nixpkgs.legacyPackages.${system};
					zig = zig-overlay.packages.${system}."0.16.0";
					zigSource = pkgs.lib.fileset.toSource {
						root = ./.;
						fileset = pkgs.lib.fileset.unions [ ./build.zig ./build.zig.zon ./src ];
					};
					zigDeps = pkgs.stdenv.mkDerivation {
						pname = "glob-zig-deps";
						version = "0.3.0";
						src = zigSource;
						nativeBuildInputs = [ zig pkgs.git pkgs.cacert ];
						outputHashMode = "recursive";
						outputHashAlgo = "sha256";
						outputHash = "sha256-yA9uVSSIvZscrL30qyVzy/LnZIS7F5suQHOhm15mukQ=";
						dontConfigure = true;
						dontFixup = true;
						buildPhase = ''
							export ZIG_GLOBAL_CACHE_DIR=$TMPDIR/zig-fetch
							export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
							export GIT_SSL_CAINFO=$SSL_CERT_FILE
							zig build --fetch=all
						'';
						installPhase = ''
							mkdir -p "$out"
							cp -R "$ZIG_GLOBAL_CACHE_DIR/p" "$out/p"
						'';
					};
					wasm = import ./web/wasm.nix { inherit pkgs zig zigDeps zigSource; };
					elmPkgs = elm-nixpkgs.legacyPackages.${system};
					guide = import ./web/elm { pkgs = elmPkgs; };
					elmChecks = import ./web/elm/checks.nix { pkgs = elmPkgs; };
					pages = import ./web/pages.nix {
						inherit pkgs zig wasm guide;
						source = pkgs.lib.fileset.toSource {
							root = ./.;
							fileset = pkgs.lib.fileset.unions [ ./README.md ./LICENSE ./web ];
						};
					};
					package = pkgs.stdenv.mkDerivation {
						pname = "glob";
						version = "0.3.0";
						src = zigSource;
						strictDeps = true;
						nativeBuildInputs = [ zig ];
						dontConfigure = true;
						buildPhase = ''
							runHook preBuild
							export ZIG_GLOBAL_CACHE_DIR=$TMPDIR/zig-cache
							mkdir -p "$ZIG_GLOBAL_CACHE_DIR"
							cp -R ${zigDeps}/p "$ZIG_GLOBAL_CACHE_DIR/"
							chmod -R u+w "$ZIG_GLOBAL_CACHE_DIR"
							zig_jobs=()
							if [ "''${NIX_BUILD_CORES:-0}" -gt 0 ]; then zig_jobs=(-j"$NIX_BUILD_CORES"); fi
							zig build "''${zig_jobs[@]}" -Doptimize=ReleaseFast -Dbuild-revision=${buildRevision} --prefix "$out" ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux "-Dtarget=${pkgs.stdenv.hostPlatform.parsed.cpu.name}-linux-musl"}
							runHook postBuild
						'';
						installPhase = "true";
						meta = {
							description = "Explicit pathname expansion backed by globlike";
							homepage = "https://github.com/pmarreck/glob";
							license = pkgs.lib.licenses.mit;
							mainProgram = "glob";
							platforms = systems;
						};
					};
					testTools = [ pkgs.bash pkgs.coreutils pkgs.gnugrep pkgs.gnused pkgs.git ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.binutils pkgs.glibc.bin pkgs.strace pkgs.util-linux ];
					test = pkgs.stdenvNoCC.mkDerivation {
						pname = "glob-tests";
						version = "0.3.0";
						src = self;
						strictDeps = true;
						nativeBuildInputs = testTools ++ [ pkgs.nodejs ];
						GLOB_PAGES = pages;
						GLOB_ELM_CHECKS = elmChecks;
						dontBuild = true;
						doCheck = true;
						GLOB_BIN = "${package}/bin/glob";
						checkPhase = ''
							runHook preCheck
							patchShebangs test tests/cli/glob_test tests/cli/static_binary_test tests/cli/traversal_test tests/cli/exclusions_test tests/compat/dotfiles_glob_test tests/compat/dotfiles_no_compgen_test
							./test
							${package}/bin/glob --about >/dev/null
							runHook postCheck
						'';
						installPhase = ''
							mkdir -p "$out"
							printf 'tests passed\n' > "$out/result"
						'';
					};
				in { inherit package test wasm pages guide elmChecks; };
		in {
			packages = forAllSystems (system: let built = products system; in {
				default = built.package;
				glob = built.package;
				wasm = built.wasm;
				pages = built.pages;
				elm-checks = built.elmChecks;
			});
			apps = forAllSystems (system: {
				default = { type = "app"; program = "${self.packages.${system}.default}/bin/glob"; meta.description = "Explicit pathname expansion backed by globlike"; };
				glob = self.apps.${system}.default;
			});
			checks = forAllSystems (system: let built = products system; in {
				build = built.package;
				test = built.test;
				guide = built.guide;
				elm = built.elmChecks;
			});
			devShells = forAllSystems (system: let pkgs = nixpkgs.legacyPackages.${system}; in {
				default = pkgs.mkShell {
					packages = [ pkgs.bashInteractive pkgs.nodejs pkgs.luajit pkgs.shellcheck pkgs.git zig-overlay.packages.${system}."0.16.0" ]
						++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.binutils pkgs.strace pkgs.util-linux ];
				};
			});
		};
}

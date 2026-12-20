{
  description = "Verify the published glob Pages artifact";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs = { self, nixpkgs }: let
    pkgs = nixpkgs.legacyPackages.x86_64-linux;
  in {
    checks.x86_64-linux.pages = pkgs.runCommand "glob-deployment-test" {
      nativeBuildInputs = [ pkgs.nodejs ];
    } ''
      cd ${./docs}
      sha256sum --check ${./site.sha256}
      cmp index.html README.html
      node ${./smoke.mjs}
      touch "$out"
    '';
  };
}

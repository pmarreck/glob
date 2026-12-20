module Guide exposing (Input, Phase(..), Problem(..), command, defaults, entries, explain, mask, receive, validate)

import Json.Decode as D
import Set


type alias Input =
    { pattern : String, paths : String, hidden : Bool, gitignored : Bool, insensitive : Bool }


defaults : String -> String -> Input
defaults pattern paths =
    Input pattern paths False False False


type Phase
    = Loading
    | Running
    | Canceled
    | Failed Problem
    | Success (List String)


type Problem
    = InvalidReply
    | Syntax
    | Limit
    | Unavailable
    | Timeout
    | InvalidPaths
    | TooMany
    | InvalidPattern
    | Empty


receive : Int -> Int -> D.Value -> Phase -> Phase
receive current arrived raw phase =
    if current /= arrived || phase /= Running then
        phase

    else
        case D.decodeValue resultDecoder raw of
            Ok result ->
                result

            Err _ ->
                Failed InvalidReply


resultDecoder : D.Decoder Phase
resultDecoder =
    D.field "kind" D.string
        |> D.andThen
            (\kind ->
                case kind of
                    "ok" ->
                        D.map Success (D.field "matches" (D.list D.string))

                    "syntax" ->
                        D.succeed (Failed Syntax)

                    "limit" ->
                        D.succeed (Failed Limit)

                    "unavailable" ->
                        D.succeed (Failed Unavailable)

                    "timeout" ->
                        D.succeed (Failed Timeout)

                    _ ->
                        D.fail "Unknown worker outcome"
            )


printable : String -> Bool
printable =
    String.all (\c -> c >= ' ' && c <= '~')


entries : String -> Result Problem (List String)
entries raw =
    let
        files : List String
        files =
            ".gitignore" :: List.filter (\line -> line /= "") (String.lines raw)

        valid : String -> Bool
        valid path =
            String.length path
                <= 96
                && printable path
                && List.all (\part -> not (List.member part [ "", ".", ".." ])) (String.split "/" path)

        parents : String -> List String
        parents path =
            case String.split "/" path |> List.reverse |> List.drop 1 of
                [] ->
                    []

                parts ->
                    let
                        parent : String
                        parent =
                            String.join "/" (List.reverse parts)
                    in
                    parent :: parents parent
    in
    if String.length raw > 2048 || List.length files > 64 then
        Err TooMany

    else if not (List.all valid files) then
        Err InvalidPaths

    else
        let
            directories : Set.Set String
            directories =
                Set.fromList (List.concatMap parents files)
        in
        if List.any (\file -> Set.member file directories) files then
            Err InvalidPaths

        else
            let
                candidates : List String
                candidates =
                    Set.union directories (Set.fromList files) |> Set.toList
            in
            if List.length candidates > 64 || String.length (String.join "\n" candidates) > 3999 then
                Err TooMany

            else
                Ok candidates


validate : Input -> Result Problem (List String)
validate input =
    if String.isEmpty input.pattern then
        Err Empty

    else if String.length input.pattern > 96 || not (printable input.pattern) || String.startsWith "/" input.pattern || List.member ".." (String.split "/" input.pattern) then
        Err InvalidPattern

    else
        entries input.paths


mask : Input -> Int
mask input =
    let
        bit : Bool -> Int -> Int
        bit enabled n =
            if enabled then
                n

            else
                0
    in
    bit input.hidden 1 + bit input.gitignored 2 + bit input.insensitive 4


command : Input -> String
command input =
    let
        option : Bool -> String -> String
        option enabled name =
            if enabled then
                " " ++ name

            else
                ""
    in
    "glob --mute"
        ++ option input.hidden "--hidden"
        ++ option input.gitignored "--gitignored"
        ++ option input.insensitive "-i"
        ++ option (String.startsWith "-" input.pattern) "--"
        ++ " '"
        ++ String.replace "'" "'\\''" input.pattern
        ++ "'"


explain : String -> String
explain pattern =
    if String.contains "**/" pattern then
        "**/ can span zero directories. Try *.jpg to stay at the root."

    else if String.contains "{" pattern then
        "Each comma inside braces adds another alternative. Quote the whole pattern in your shell."

    else if String.contains "?" pattern then
        "? consumes exactly one character within a name."

    else if String.contains "[" pattern then
        "Brackets match one character from a set or range."

    else if String.contains "*" pattern then
        "* stays within one path component. Try **/*.jpg to search subdirectories."

    else
        "This demo checks literal names against the sample. The CLI can also pass literal arguments through."

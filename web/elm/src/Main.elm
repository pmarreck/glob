port module Main exposing (Model, Msg, main)

import Browser
import Guide exposing (Input, Phase(..), Problem(..))
import Html exposing (Html, a, button, code, details, div, h2, input, label, li, node, p, pre, section, span, summary, text, textarea, ul)
import Html.Attributes as A exposing (attribute, class, id)
import Html.Events exposing (onCheck, onClick, onInput)
import Json.Decode as D
import Json.Encode as E
import Set


port effect : E.Value -> Cmd msg


port response : (D.Value -> msg) -> Sub msg


type alias Sample =
    { pattern : String, files : List String, ignore : String, example : String }


sampleDecoder : D.Decoder Sample
sampleDecoder =
    D.map4 Sample (D.field "pattern" D.string) (D.field "files" (D.list D.string)) (D.field "ignore" D.string) (D.field "example" D.string)


type Copy
    = Available
    | Copying
    | Copied
    | SelectText


type Model
    = InvalidSample D.Error
    | Active Session


type alias Session =
    { sample : Sample, input : Input, phase : Phase, serial : Int, copy : Copy }


type Msg
    = Pattern String
    | Paths String
    | Hidden Bool
    | Gitignored Bool
    | Insensitive Bool
    | Reset
    | Cancel
    | Focus
    | CopyCommand
    | Reply D.Value


main : Program D.Value Model Msg
main =
    Browser.element { init = init, update = update, view = view, subscriptions = always (response Reply) }


original : Sample -> Input
original sample =
    Guide.defaults sample.pattern (String.join "\n" sample.files)


init : D.Value -> ( Model, Cmd Msg )
init raw =
    case D.decodeValue sampleDecoder raw of
        Ok sample ->
            ( Active (Session sample (original sample) Loading 0 Available), send 0 "load" [] )

        Err error ->
            ( InvalidSample error, Cmd.none )


send : Int -> String -> List ( String, E.Value ) -> Cmd Msg
send serial kind fields =
    effect (E.object (( "id", E.int serial ) :: ( "kind", E.string kind ) :: fields))


run : Session -> Input -> ( Session, Cmd Msg )
run model next =
    let
        serial : Int
        serial =
            model.serial + 1
    in
    case Guide.validate next of
        Err problem ->
            ( Session model.sample next (Failed problem) serial Available, send serial "cancel" [] )

        Ok paths ->
            ( Session model.sample next Running serial Available
            , send serial
                "run"
                [ ( "pattern", E.string next.pattern )
                , ( "mask", E.int (Guide.mask next) )
                , ( "paths", E.list E.string paths )
                , ( "ignore", E.string model.sample.ignore )
                ]
            )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        InvalidSample _ ->
            ( model, Cmd.none )

        Active session ->
            transition msg session |> Tuple.mapFirst Active


transition : Msg -> Session -> ( Session, Cmd Msg )
transition msg model =
    let
        current : Input
        current =
            model.input
    in
    case msg of
        Pattern value ->
            run model { current | pattern = value }

        Paths value ->
            run model { current | paths = value }

        Hidden enabled ->
            run model { current | hidden = enabled }

        Gitignored enabled ->
            run model { current | gitignored = enabled }

        Insensitive enabled ->
            run model { current | insensitive = enabled }

        Reset ->
            run model (original model.sample)

        Cancel ->
            ( { model | phase = Canceled }, send model.serial "cancel" [] )

        Focus ->
            ( model, send model.serial "focus" [] )

        CopyCommand ->
            ( { model | copy = Copying }, send model.serial "copy" [ ( "command", E.string (Guide.command current) ) ] )

        Reply raw ->
            handleReply raw model


handleReply : D.Value -> Session -> ( Session, Cmd Msg )
handleReply raw model =
    case D.decodeValue (D.field "id" D.int) raw of
        Err _ ->
            ( { model | phase = Failed InvalidReply }, send model.serial "cancel" [] )

        Ok serial ->
            if serial /= model.serial then
                ( model, Cmd.none )

            else
                case D.decodeValue (D.field "kind" D.string) raw of
                    Ok "loaded" ->
                        if model.phase == Loading then
                            run model model.input

                        else
                            ( model, Cmd.none )

                    Ok "copy" ->
                        if model.copy == Copying then
                            if D.decodeValue (D.field "ok" D.bool) raw == Ok True then
                                ( { model | copy = Copied }, Cmd.none )

                            else
                                ( { model | copy = SelectText }, Cmd.none )

                        else
                            ( model, Cmd.none )

                    _ ->
                        if model.phase == Loading then
                            ( { model | phase = Failed Unavailable }, Cmd.none )

                        else
                            let
                                result : Phase
                                result =
                                    case D.decodeValue (D.field "data" D.value) raw of
                                        Ok payload ->
                                            Guide.receive model.serial serial payload model.phase

                                        Err _ ->
                                            Failed Unavailable
                            in
                            ( { model | phase = result }
                            , case result of
                                Success _ ->
                                    if serial == 1 && model.phase == Running then
                                        send serial "autofocus" []

                                    else
                                        Cmd.none

                                _ ->
                                    Cmd.none
                            )


flag : String -> Bool -> (Bool -> Msg) -> Html Msg
flag name checked toggle =
    label [] [ input [ A.type_ "checkbox", A.checked checked, onCheck toggle ] [], text name ]


controls : String -> Input -> Html Msg
controls start current =
    let
        preset : String -> Html Msg
        preset value =
            button [ attribute "data-pattern" value, attribute "aria-pressed" (boolean (current.pattern == value)), onClick (Pattern value) ] [ text value ]
    in
    div [ id "controls" ]
        [ label [ A.for "pattern" ] [ text "Type one pattern without quotes. Matches update as you edit." ]
        , div [ class "prompt" ]
            [ span [ attribute "aria-hidden" "true" ] [ text "❯" ]
            , input [ id "pattern", A.type_ "text", A.maxlength 96, A.autocomplete False, A.spellcheck False, attribute "autocapitalize" "off", A.value current.pattern, onInput Pattern ] []
            ]
        , div [ class "presets" ] (List.map preset [ start, "*.jpg", "**/*.jpg", "photos/*", "**/0?.jpg" ])
        , div [ class "flags" ] [ flag "--hidden" current.hidden Hidden, flag "--gitignored" current.gitignored Gitignored, flag "-i" current.insensitive Insensitive ]
        ]


boolean : Bool -> String
boolean enabled =
    if enabled then
        "true"

    else
        "false"


copyLabel : Copy -> String
copyLabel copy =
    case copy of
        Available ->
            "Copy command"

        Copying ->
            "Copying…"

        Copied ->
            "Copied"

        SelectText ->
            "Select text below"


problemText : Problem -> String
problemText error =
    case error of
        InvalidReply ->
            "Invalid reply from the local matcher. Reset to try again."

        Syntax ->
            "glob: Check the pattern syntax."

        Limit ->
            "Pattern exceeds the demo expansion limit. Try fewer alternatives."

        Unavailable ->
            "Local matching is unavailable. The original example is shown below."

        Timeout ->
            "Pattern took too long. Try a simpler one."

        InvalidPaths ->
            "Use relative printable ASCII filenames up to 96 characters. Avoid . and .. segments or using a file as a directory."

        TooMany ->
            "The sample can hold up to 64 entries including directories and 4096 bytes of paths and pattern."

        InvalidPattern ->
            "Enter up to 96 printable ASCII characters and stay inside the sample tree."

        Empty ->
            "Enter a pattern to find paths in this tree."


type alias Output =
    { state : String, hint : String, matches : List String }


output : Session -> Output
output model =
    case model.phase of
        Loading ->
            Output "Loading" "Preparing the local matcher…" []

        Running ->
            Output "Matching…" "Editing or resetting cancels this run." []

        Canceled ->
            Output "Canceled" "Change the pattern or reset to try again." []

        Failed problem ->
            Output
                (if problem == Syntax then
                    "Local WASM · exit 2"

                 else
                    "Demo stopped"
                )
                (problemText problem)
                []

        Success [] ->
            Output "Local WASM · exit 1" "glob: No matches in this sample." []

        Success matches ->
            Output "Local WASM · exit 0" (Guide.explain model.input.pattern) matches


view : Model -> Html Msg
view model =
    case model of
        InvalidSample error ->
            section [ id "demo", attribute "role" "alert" ]
                [ p [] [ text "Unable to load the sample tree." ], pre [] [ text (D.errorToString error) ] ]

        Active session ->
            workspace session


workspace : Session -> Html Msg
workspace model =
    let
        result : Output
        result =
            output model

        fallback : Bool
        fallback =
            model.phase == Loading || model.phase == Failed Unavailable

        succeeded : Bool
        succeeded =
            case model.phase of
                Success _ ->
                    True

                _ ->
                    False

        transcript : String
        transcript =
            if fallback || model.phase == Failed InvalidPattern then
                ""

            else
                String.join "\n" (("$ " ++ Guide.command model.input) :: result.matches)
    in
    section [ id "demo", attribute "aria-label" "Interactive example", attribute "data-ready" (boolean (model.phase /= Running && model.phase /= Loading)) ]
        [ div [ class "console" ]
            [ div [ class "row" ]
                [ h2 [] [ text "Pattern" ], a [ A.href "#usage" ] [ text "Help" ], button [ id "reset", onClick Reset, A.disabled fallback ] [ text "↺ Reset" ] ]
            , if fallback then
                text ""

              else
                controls model.sample.pattern model.input
            , div [ class "row" ]
                [ span [ class "tag", id "state" ] [ text result.state ]
                , button [ id "copy", A.hidden (not succeeded), onClick CopyCommand, A.disabled (model.copy == Copying) ] [ text (copyLabel model.copy) ]
                , button [ id "cancel", A.hidden (model.phase /= Running), onClick Cancel ] [ text "Cancel" ]
                ]
            , p [ id "hint", attribute "role" "status" ] [ text result.hint ]
            , pre [ id "example", A.hidden (not fallback) ] [ text model.sample.example ]
            , button [ id "display", attribute "aria-label" "Focus the pattern field", onClick Focus, A.hidden (String.isEmpty transcript || model.copy == SelectText) ]
                [ node "glob-output" [ id "tty", attribute "inert" "", attribute "aria-hidden" "true", A.property "transcript" (E.string transcript) ] [] ]
            , pre [ id "accessible" ] [ text transcript ]
            ]
        , tree model result.matches
        ]


tree : Session -> List String -> Html Msg
tree model matches =
    let
        files : Set.Set String
        files =
            Set.fromList (".gitignore" :: String.lines model.input.paths)

        item : String -> Html Msg
        item path =
            let
                matched : Bool
                matched =
                    List.member path matches

                parts : List String
                parts =
                    String.split "/" path
            in
            li
                [ attribute "data-path" path
                , attribute "style" ("--depth:" ++ String.fromInt (List.length parts - 1))
                , A.classList [ ( "folder", not (Set.member path files) ), ( "file", Set.member path files ), ( "hit", matched ) ]
                , attribute "aria-label"
                    (if matched then
                        path ++ ", matched"

                     else
                        path
                    )
                ]
                [ text (List.reverse parts |> List.head |> Maybe.withDefault path) ]

        order : String -> List ( Int, String )
        order path =
            String.split "/" path
                |> List.map
                    (\part ->
                        ( if String.startsWith "." part then
                            1

                          else
                            0
                        , part
                        )
                    )

        count : Int
        count =
            List.length matches
    in
    div [ class "tree" ]
        [ div [ class "row" ]
            [ h2 [] [ text "Sample files" ]
            , node "output"
                [ id "count" ]
                [ text
                    (String.fromInt count
                        ++ (if count == 1 then
                                " match"

                            else
                                " matches"
                           )
                    )
                ]
            ]
        , ul [] (Guide.entries model.input.paths |> Result.withDefault [] |> List.sortBy order |> List.map item)
        , p [] [ code [] [ text ".gitignore" ], text " contains ", code [] [ text model.sample.ignore ] ]
        , details [ A.hidden (model.phase == Loading || model.phase == Failed Unavailable) ]
            [ summary [] [ text "Edit sample paths" ]
            , label [ A.for "paths" ] [ text "One relative filename per line. The ignore rule stays in place." ]
            , textarea [ id "paths", A.maxlength 2048, A.rows 8, A.spellcheck False, A.value model.input.paths, onInput Paths ] []
            ]
        ]

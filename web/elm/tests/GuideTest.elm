module GuideTest exposing (suite)

import Expect
import Guide exposing (Phase(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


reply : String -> Decode.Value
reply payload =
    Decode.decodeString Decode.value payload |> Result.withDefault Encode.null


suite : Test
suite =
    describe "Local matching"
        [ test "discard obsolete, duplicate and canceled replies" <|
            \_ ->
                let
                    ok : Decode.Value
                    ok =
                        reply """{"kind":"ok","matches":["a.jpg"]}"""
                in
                Expect.equal [ Running, Canceled, Failed Guide.Syntax, Success [ "a.jpg" ] ]
                    [ Guide.receive 3 2 ok Running
                    , Guide.receive 3 3 ok Canceled
                    , Guide.receive 3 3 ok (Failed Guide.Syntax)
                    , Guide.receive 3 3 ok Running
                    ]
        , test "missing, null, malformed and unknown responses cannot report success" <|
            \_ ->
                [ """{"kind":"ok"}""", """{"kind":"ok","matches":null}""", """{"kind":"ok","matches":[42]}""", """{"kind":"other"}""" ]
                    |> List.map (\raw -> Guide.receive 1 1 (reply raw) Running)
                    |> Expect.equal (List.repeat 4 (Failed Guide.InvalidReply))
        , test "quote single quotes and protect option-like patterns" <|
            \_ ->
                let
                    input : Guide.Input
                    input =
                        Guide.defaults "-a'b" "a.jpg"
                in
                Expect.equal "glob --mute --hidden -i -- '-a'\\''b'" (Guide.command { input | hidden = True, insensitive = True })
        , test "derive directories, deduplicate files, and retain the ignore fixture" <|
            \_ ->
                Guide.entries "a/b/c.jpg\na/b/c.jpg\na/b/d.txt"
                    |> Expect.equal (Ok [ ".gitignore", "a", "a/b", "a/b/c.jpg", "a/b/d.txt" ])
        , test "reject paths outside the tree, collisions, and excess candidates" <|
            \_ ->
                [ "../x", "a/../b", "a//b", "/x", "x\nx/y", ".gitignore/foo", String.repeat 65 "a/" ++ "x" ]
                    |> List.map Guide.entries
                    |> List.all (\result -> Result.toMaybe result == Nothing)
                    |> Expect.equal True
        ]

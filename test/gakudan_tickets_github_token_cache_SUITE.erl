-module(gakudan_tickets_github_token_cache_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1]).
-export([
    returns_token_from_github/1,
    rejects_non_binary_token/1,
    rejects_missing_expiry/1,
    rejects_malformed_expiry/1
]).

all() ->
    [
        returns_token_from_github,
        rejects_non_binary_token,
        rejects_missing_expiry,
        rejects_malformed_expiry
    ].

init_per_suite(Config) ->
    {ok, _} = application:ensure_all_started(gakudan_tickets_github),
    Key = public_key:generate_key({rsa, 1024, 65537}),
    Pem = public_key:pem_encode([public_key:pem_entry_encode('RSAPrivateKey', Key)]),
    [{pem, Pem} | Config].

end_per_suite(_Config) ->
    ok = application:stop(gakudan_tickets_github).

returns_token_from_github(Config) ->
    Body = ~"{\"token\":\"ghs_abc\",\"expires_at\":\"2099-01-01T00:00:00Z\"}",
    ?assertEqual({ok, ~"ghs_abc"}, get_token(Config, 1, Body)).

rejects_non_binary_token(Config) ->
    Body = ~"{\"token\":null,\"expires_at\":\"2099-01-01T00:00:00Z\"}",
    ?assertEqual(
        {error, {bad_token_response, unexpected_shape}}, get_token(Config, 2, Body)
    ).

rejects_missing_expiry(Config) ->
    ?assertEqual(
        {error, {bad_token_response, unexpected_shape}},
        get_token(Config, 3, ~"{\"token\":\"ghs_abc\"}")
    ).

rejects_malformed_expiry(Config) ->
    Body = ~"{\"token\":\"ghs_abc\",\"expires_at\":\"soon\"}",
    ?assertMatch({error, {bad_token_response, _}}, get_token(Config, 4, Body)).

%% --- helpers ---

get_token(Config, InstallationId, Body) ->
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {reuseaddr, true}]),
    {ok, Port} = inet:port(Listen),
    Server = spawn_link(fun() -> serve(Listen, Body) end),
    ok = gen_tcp:controlling_process(Listen, Server),
    gakudan_tickets_github_token_cache:get_token(#{
        app_id => 1,
        installation_id => InstallationId,
        private_key_pem => ?config(pem, Config),
        base_url => iolist_to_binary(["http://127.0.0.1:", integer_to_list(Port)])
    }).

serve(Listen, Body) ->
    {ok, Sock} = gen_tcp:accept(Listen),
    {ok, _Request} = gen_tcp:recv(Sock, 0),
    Response = [
        ~"HTTP/1.1 201 Created\r\n",
        ~"content-type: application/json\r\n",
        ~"connection: close\r\n",
        ~"content-length: ",
        integer_to_binary(byte_size(Body)),
        ~"\r\n\r\n",
        Body
    ],
    ok = gen_tcp:send(Sock, Response),
    ok = gen_tcp:close(Sock),
    gen_tcp:close(Listen).

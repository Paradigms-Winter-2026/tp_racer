defmodule TpRacer.GamesTest do
  use TpRacer.DataCase

  import TpRacer.AccountsFixtures
  import TpRacer.GamesFixtures

  alias TpRacer.Games
  alias TpRacer.Games.{Game, GamePlayer, Player, Room, RoundResults}

  @game_attrs %{word_count: 10, character_count: 50}

  describe "create_game/2" do
    test "creates a game and joins the user" do
      scope = user_scope_fixture()

      assert {:ok, %Game{} = game} = Games.create_game(scope, valid_game_attributes())
      assert is_nil(game.start_time), "a game has no start time until the race starts"
      assert Repo.get_by(GamePlayer, game_id: game.id, user_id: scope.user.id)
    end

    test "returns an error changeset with invalid attrs" do
      scope = user_scope_fixture()

      assert {:error, changeset} = Games.create_game(scope, %{word_count: 0})
      assert %{word_count: [_], character_count: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "join_game/2" do
    test "another user can join an existing game" do
      game = game_fixture(user_scope_fixture())
      other = user_scope_fixture()

      assert {:ok, %GamePlayer{}} = Games.join_game(other, game)
    end

    test "a user cannot join the same game twice" do
      scope = user_scope_fixture()
      game = game_fixture(scope)

      assert {:error, %Ecto.Changeset{}} = Games.join_game(scope, game)
    end
  end

  describe "start_game/2" do
    test "sets the start time to now" do
      scope = user_scope_fixture()
      game = game_fixture(scope)
      before = DateTime.utc_now()

      assert {:ok, %Game{start_time: %DateTime{} = start_time}} = Games.start_game(scope, game)
      assert DateTime.compare(start_time, before) != :lt
      assert Repo.get!(Game, game.id).start_time == start_time
    end

    test "excludes the time before the start from play_ms" do
      scope = user_scope_fixture()
      game = game_fixture(scope)

      # Everything up to here is lobby time: the game exists but has not started.
      lobby_ended_at = DateTime.utc_now()

      {:ok, game} = Games.start_game(scope, game)
      assert {:ok, player} = Games.finish_game(scope, game, %{characters_typed: 160, errors: 0})
      finished_at = DateTime.utc_now()

      # The clock starts at start_game/2, not at create_game/2...
      assert DateTime.compare(game.start_time, lobby_ended_at) != :lt

      # ...so play_ms can be no longer than the time since the lobby ended.
      since_lobby_ms =
        finished_at |> DateTime.diff(lobby_ended_at, :microsecond) |> Kernel./(1000) |> ceil()

      assert player.play_ms <= since_lobby_ms
    end

    test "any player who joined can start it, but only once" do
      first = user_scope_fixture()
      second = user_scope_fixture()
      game = game_fixture(first)
      {:ok, _} = Games.join_game(second, game)

      assert {:ok, started} = Games.start_game(second, game)
      assert {:error, :already_started} = Games.start_game(first, game)
      assert Repo.get!(Game, game.id).start_time == started.start_time
    end

    test "returns :not_found when the user never joined" do
      game = game_fixture(user_scope_fixture())

      assert {:error, :not_found} = Games.start_game(user_scope_fixture(), game)
      assert is_nil(Repo.get!(Game, game.id).start_time)
    end
  end

  describe "finish_game/3" do
    test "records the result, timing it from the game's start" do
      scope = user_scope_fixture()
      game = scope |> game_fixture() |> backdate_game(5_000)

      assert {:ok, player} = Games.finish_game(scope, game, %{characters_typed: 160, errors: 0})

      # Measured on the server, so allow for the time the call itself takes.
      assert player.play_ms in 5_000..6_000
      assert player.characters_typed == 160
      assert player.ranking == 1
    end

    test "ignores a client-supplied play_ms and ranking" do
      scope = user_scope_fixture()
      game = scope |> game_fixture() |> backdate_game(5_000)

      assert {:ok, player} =
               Games.finish_game(scope, game, %{
                 "play_ms" => 1,
                 "ranking" => 5,
                 "characters_typed" => 160,
                 "errors" => 0
               })

      assert player.play_ms >= 5_000
      assert player.ranking == 1
    end

    test "ranks players in finish order, which matches play_ms order" do
      first = user_scope_fixture()
      second = user_scope_fixture()
      third = user_scope_fixture()
      game = first |> game_fixture() |> backdate_game(5_000)
      {:ok, _} = Games.join_game(second, game)
      {:ok, _} = Games.join_game(third, game)

      attrs = %{characters_typed: 160, errors: 0}
      assert {:ok, %{ranking: 1} = a} = Games.finish_game(second, game, attrs)
      assert {:ok, %{ranking: 2} = b} = Games.finish_game(first, game, attrs)
      assert {:ok, %{ranking: 3} = c} = Games.finish_game(third, game, attrs)

      assert a.play_ms <= b.play_ms and b.play_ms <= c.play_ms
    end

    test "requires characters_typed" do
      scope = user_scope_fixture()
      game = started_game_fixture(scope)

      assert {:error, changeset} = Games.finish_game(scope, game, %{})
      assert %{characters_typed: ["can't be blank"]} = errors_on(changeset)
      assert [%{completed: false}] = Games.list_games(scope)
    end

    test "requires errors" do
      scope = user_scope_fixture()
      game = started_game_fixture(scope)

      assert {:error, changeset} = Games.finish_game(scope, game, %{characters_typed: 160})
      assert %{errors: ["can't be blank"]} = errors_on(changeset)
      assert [%{completed: false}] = Games.list_games(scope)
    end

    test "rejects a negative errors count" do
      scope = user_scope_fixture()
      game = started_game_fixture(scope)

      assert {:error, changeset} =
               Games.finish_game(scope, game, %{characters_typed: 160, errors: -1})

      assert %{errors: ["must be greater than or equal to 0"]} = errors_on(changeset)
    end

    test "allows characters_typed below the game's character_count (a wrong word can skip ahead)" do
      scope = user_scope_fixture()
      game = started_game_fixture(scope, %{character_count: 150})

      assert {:ok, %{characters_typed: 20, errors: 10}} =
               Games.finish_game(scope, game, %{characters_typed: 20, errors: 10})
    end

    test "does not overwrite a recorded result" do
      scope = user_scope_fixture()
      game = started_game_fixture(scope)

      assert {:ok, player} = Games.finish_game(scope, game, %{characters_typed: 160, errors: 0})

      assert {:error, :already_finished} =
               Games.finish_game(scope, game, %{characters_typed: 100})

      assert [%{play_ms: play_ms}] = Games.list_games(scope)
      assert play_ms == player.play_ms
    end

    test "the database rejects overwriting a recorded result" do
      scope = user_scope_fixture()
      game = started_game_fixture(scope)

      {:ok, player} = Games.finish_game(scope, game, %{characters_typed: 160, errors: 0})

      # Bypass the context's guard to exercise the database trigger directly.
      assert {:error, changeset} =
               player
               |> GamePlayer.result_changeset(%{}, player.play_ms + 1, player.ranking)
               |> Repo.update()

      assert %{play_ms: ["result has already been recorded"]} = errors_on(changeset)
      assert [%{play_ms: play_ms}] = Games.list_games(scope)
      assert play_ms == player.play_ms
    end

    test "returns :not_started before the race starts" do
      scope = user_scope_fixture()
      game = game_fixture(scope)

      assert {:error, :not_started} = Games.finish_game(scope, game, %{characters_typed: 160})
      assert [%{completed: false}] = Games.list_games(scope)
    end

    test "returns :not_found when the user never joined" do
      game = started_game_fixture(user_scope_fixture())

      assert {:error, :not_found} =
               Games.finish_game(user_scope_fixture(), game, %{characters_typed: 160})
    end
  end

  describe "list_games/2" do
    setup do
      scope = user_scope_fixture()

      finished =
        finished_game_fixture(scope, %{character_count: 150}, %{
          play_ms: 60_000,
          characters_typed: 200,
          errors: 50
        })

      unfinished = game_fixture(scope)

      %{scope: scope, finished: finished, unfinished: unfinished}
    end

    test "returns the user's games with derived stats", %{scope: scope} = ctx do
      games = Games.list_games(scope)
      assert length(games) == 2

      done = Enum.find(games, &(&1.id == ctx.finished.id))
      assert done.completed
      assert done.wpm == 30.0
      assert done.raw_wpm == 40.0
      assert done.accuracy == 75.0

      not_done = Enum.find(games, &(&1.id == ctx.unfinished.id))
      refute not_done.completed
      assert is_nil(not_done.wpm)
    end

    test "filters by completion", %{scope: scope} = ctx do
      assert [%{id: id}] = Games.list_games(scope, "completed")
      assert id == ctx.finished.id

      assert [%{id: id}] = Games.list_games(scope, "incomplete")
      assert id == ctx.unfinished.id

      assert length(Games.list_games(scope, "all")) == 2
      assert length(Games.list_games(scope, "bogus")) == 2
    end

    test "does not return other users' games" do
      assert Games.list_games(user_scope_fixture()) == []
    end
  end

  describe "user_stats/1" do
    test "aggregates the user's games" do
      scope = user_scope_fixture()
      finished_game_fixture(scope, %{}, %{play_ms: 10_000})
      finished_game_fixture(scope, %{}, %{play_ms: 20_000})
      game_fixture(scope)

      assert Games.user_stats(scope) == %{
               tests_started: 3,
               tests_completed: 2,
               time_typing_ms: 30_000
             }
    end

    test "returns zeros for a user with no games" do
      assert Games.user_stats(user_scope_fixture()) == %{
               tests_started: 0,
               tests_completed: 0,
               time_typing_ms: 0
             }
    end
  end

  describe "RoundResults.rank_players/1" do
    test "ranks fastest first and gives ties the same ranking" do
      players = [
        %{name: "c", user_id: 3, play_ms: 40_000, characters_typed: 60},
        %{name: "a", user_id: 1, play_ms: 30_000, characters_typed: 60},
        %{name: "b", user_id: 2, play_ms: 30_000, characters_typed: 60}
      ]

      assert [1, 1, 3] = players |> RoundResults.rank_players() |> Enum.map(& &1.ranking)
    end

    test "players who did not finish come last with no ranking" do
      players = [
        %{name: "dnf1", user_id: 1, play_ms: nil, characters_typed: 5},
        %{name: "dnf2", user_id: 2, play_ms: nil, characters_typed: 9},
        %{name: "fast", user_id: 3, play_ms: 10_000, characters_typed: 60}
      ]

      ranked = RoundResults.rank_players(players)
      assert hd(ranked).name == "fast"
      assert [1, nil, nil] = Enum.map(ranked, & &1.ranking)
    end
  end

  describe "RoundResults.to_save/1" do
    test "drops guests but keeps the ranking earned against them" do
      players = [
        %{name: "guest", user_id: nil, play_ms: 10_000, characters_typed: 60, errors: 0},
        %{name: "user", user_id: 1, play_ms: 20_000, characters_typed: 60, errors: 0}
      ]

      assert [%{user_id: 1, ranking: 2}] = RoundResults.to_save(players)
    end

    test "clears characters_typed and errors for players who did not finish" do
      players = [%{name: "u", user_id: 1, play_ms: nil, characters_typed: 12, errors: 3}]

      assert [%{play_ms: nil, ranking: nil, characters_typed: nil, errors: nil}] =
               RoundResults.to_save(players)
    end
  end

  describe "save_round/2" do
    test "saves the game and rows for logged-in players only" do
      winner = user_fixture()
      slow = user_fixture()

      players = [
        %{name: "guest", user_id: nil, play_ms: 5_000, characters_typed: 55, errors: 0},
        %{name: "slow", user_id: slow.id, play_ms: 30_000, characters_typed: 60, errors: 0},
        %{name: "winner", user_id: winner.id, play_ms: 20_000, characters_typed: 52, errors: 0}
      ]

      assert {:ok, %Game{} = game} = Games.save_round(@game_attrs, players)
      assert game.word_count == 10

      rows = Games.list_game_players(game)
      assert [{winner.id, 2}, {slow.id, 3}] == Enum.map(rows, &{&1.user_id, &1.ranking})
    end

    test "saves players who did not finish with null stats" do
      user = user_fixture()
      players = [%{name: "afk", user_id: user.id, play_ms: nil, characters_typed: 3, errors: 1}]

      assert {:ok, game} = Games.save_round(@game_attrs, players)

      assert [%{play_ms: nil, ranking: nil, characters_typed: nil}] =
               Games.list_game_players(game)
    end

    test "saves nothing when everyone is a guest" do
      players = [%{name: "guest", user_id: nil, play_ms: 5_000, characters_typed: 55, errors: 0}]

      assert {:ok, nil} = Games.save_round(@game_attrs, players)
      assert Repo.aggregate(Game, :count) == 0
    end

    test "returns an error and saves nothing for invalid game attrs" do
      user = user_fixture()
      players = [%{name: "u", user_id: user.id, play_ms: 1_000, characters_typed: 5}]

      assert {:error, %Ecto.Changeset{}} = Games.save_round(%{word_count: 10}, players)
      assert Repo.aggregate(Game, :count) == 0
    end
  end

  describe "create_room/1" do
    test "opens a room hosted by the player and returns its invite code" do
      host = Player.guest("abc123", "bread")

      assert {:ok, code} = Games.create_room(host)
      assert Room.exists?(code)
      assert Room.snapshot(code).host_id == host.id
    end
  end
end

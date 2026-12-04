defmodule TpRacer.GamesTest do
  use TpRacer.DataCase

  alias TpRacer.Games
  alias TpRacer.Games.{Game, GamePlayer}

  import TpRacer.AccountsFixtures
  import TpRacer.GamesFixtures

  describe "create_game/2" do
    test "creates a game and joins the user" do
      scope = user_scope_fixture()

      assert {:ok, %Game{} = game} = Games.create_game(scope, valid_game_attributes())
      assert %DateTime{} = game.start_time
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

  describe "finish_game/3" do
    test "records the result" do
      scope = user_scope_fixture()
      game = game_fixture(scope)

      assert {:ok, player} =
               Games.finish_game(scope, game, %{play_ms: 1000, ranking: 1, characters_typed: 160})

      assert player.play_ms == 1000
    end

    test "requires all result fields" do
      scope = user_scope_fixture()
      game = game_fixture(scope)

      assert {:error, changeset} = Games.finish_game(scope, game, %{play_ms: 1000})
      assert %{ranking: ["can't be blank"]} = errors_on(changeset)
    end

    test "does not overwrite a recorded result" do
      scope = user_scope_fixture()
      game = game_fixture(scope)
      result = %{play_ms: 1000, ranking: 1, characters_typed: 160}

      assert {:ok, _} = Games.finish_game(scope, game, result)

      assert {:error, :already_finished} =
               Games.finish_game(scope, game, %{result | play_ms: 500})

      assert [%{play_ms: 1000}] = Games.list_games(scope)
    end

    test "the database rejects overwriting a recorded result" do
      scope = user_scope_fixture()
      game = game_fixture(scope)

      {:ok, player} =
        Games.finish_game(scope, game, %{play_ms: 1000, ranking: 1, characters_typed: 160})

      # Bypass the context's guard to exercise the database trigger directly.
      assert {:error, changeset} =
               player
               |> GamePlayer.result_changeset(%{play_ms: 500})
               |> Repo.update()

      assert %{play_ms: ["result has already been recorded"]} = errors_on(changeset)
      assert [%{play_ms: 1000}] = Games.list_games(scope)
    end

    test "returns :not_found when the user never joined" do
      game = game_fixture(user_scope_fixture())

      assert {:error, :not_found} =
               Games.finish_game(user_scope_fixture(), game, %{
                 play_ms: 1000,
                 ranking: 1,
                 characters_typed: 160
               })
    end
  end

  describe "list_games/2" do
    setup do
      scope = user_scope_fixture()

      finished =
        finished_game_fixture(scope, %{character_count: 150}, %{
          play_ms: 60_000,
          characters_typed: 200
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
end

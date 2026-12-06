defmodule TpRacer.GamesTest do
  use TpRacer.DataCase

  import TpRacer.AccountsFixtures

  alias TpRacer.Games
  alias TpRacer.Games.{Game, Player, Room, RoundResults}

  @game_attrs %{word_count: 10, character_count: 50}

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
        %{name: "guest", user_id: nil, play_ms: 10_000, characters_typed: 60},
        %{name: "user", user_id: 1, play_ms: 20_000, characters_typed: 60}
      ]

      assert [%{user_id: 1, ranking: 2}] = RoundResults.to_save(players)
    end

    test "clears characters_typed for players who did not finish" do
      players = [%{name: "u", user_id: 1, play_ms: nil, characters_typed: 12}]

      assert [%{play_ms: nil, ranking: nil, characters_typed: nil}] =
               RoundResults.to_save(players)
    end
  end

  describe "save_round/2" do
    test "saves the game and rows for logged-in players only" do
      winner = user_fixture()
      slow = user_fixture()

      players = [
        %{name: "guest", user_id: nil, play_ms: 5_000, characters_typed: 55},
        %{name: "slow", user_id: slow.id, play_ms: 30_000, characters_typed: 60},
        %{name: "winner", user_id: winner.id, play_ms: 20_000, characters_typed: 52}
      ]

      assert {:ok, %Game{} = game} = Games.save_round(@game_attrs, players)
      assert game.word_count == 10

      rows = Games.list_game_players(game)
      assert [{winner.id, 2}, {slow.id, 3}] == Enum.map(rows, &{&1.user_id, &1.ranking})
    end

    test "saves players who did not finish with null stats" do
      user = user_fixture()
      players = [%{name: "afk", user_id: user.id, play_ms: nil, characters_typed: 3}]

      assert {:ok, game} = Games.save_round(@game_attrs, players)

      assert [%{play_ms: nil, ranking: nil, characters_typed: nil}] =
               Games.list_game_players(game)
    end

    test "saves nothing when everyone is a guest" do
      players = [%{name: "guest", user_id: nil, play_ms: 5_000, characters_typed: 55}]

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

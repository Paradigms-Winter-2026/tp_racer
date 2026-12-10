defmodule TpRacer.Games.LeaderboardTest do
  use TpRacer.DataCase, async: true

  import TpRacer.AccountsFixtures
  import TpRacer.LeaderboardFixtures

  alias TpRacer.Games.Leaderboard

  # Every game in these tests has 250 characters (50 words), so a 60 second
  # game is 50 WPM, and typing 250 characters is 100% accuracy.

  test "returns nothing when no games have been finished" do
    user = user_fixture()
    game_with_players_fixture([{user, nil}])

    assert Leaderboard.list_players() == []
  end

  test "calculates wpm, accuracy and wins from finished games only" do
    alice = user_fixture(%{username: "alice"})
    bob = user_fixture(%{username: "bob"})

    game_with_players_fixture([
      {alice, %{play_ms: 60_000, characters_typed: 250, ranking: 1}},
      {bob, %{play_ms: 120_000, characters_typed: 500, errors: 250, ranking: 2}}
    ])

    # Unfinished game for alice: must not affect her stats.
    game_with_players_fixture([{alice, nil}, {bob, nil}])

    assert [
             %{rank: 1, username: "alice", avg_wpm: 50.0, avg_accuracy: 100.0, wins: 1},
             %{rank: 2, username: "bob", avg_wpm: 25.0, avg_accuracy: 50.0, wins: 0}
           ] = Leaderboard.list_players(:avg_wpm)
  end

  test "a win only counts when at least two players finished" do
    alice = user_fixture(%{username: "alice"})
    bob = user_fixture(%{username: "bob"})

    # Solo game.
    game_with_players_fixture([{alice, %{play_ms: 60_000, characters_typed: 250, ranking: 1}}])
    # Bob was the only finisher.
    game_with_players_fixture([
      {alice, nil},
      {bob, %{play_ms: 60_000, characters_typed: 250, ranking: 1}}
    ])

    assert Enum.all?(Leaderboard.list_players(:wins), &(&1.wins == 0))
  end

  test "sorts by the chosen column and breaks ties by username" do
    alice = user_fixture(%{username: "alice"})
    bob = user_fixture(%{username: "bob"})
    carol = user_fixture(%{username: "carol"})

    # carol is fastest but least accurate; alice and bob are identical.
    game_with_players_fixture([
      {carol, %{play_ms: 30_000, characters_typed: 500, errors: 250, ranking: 1}},
      {alice, %{play_ms: 60_000, characters_typed: 250, ranking: 2}},
      {bob, %{play_ms: 60_000, characters_typed: 250, ranking: 3}}
    ])

    assert Enum.map(Leaderboard.list_players(:avg_wpm), & &1.username) ==
             ["carol", "alice", "bob"]

    assert Enum.map(Leaderboard.list_players(:avg_accuracy), & &1.username) ==
             ["alice", "bob", "carol"]
  end
end

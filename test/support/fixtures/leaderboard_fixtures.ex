defmodule TpRacer.LeaderboardFixtures do
  @moduledoc """
  Test helpers for setting up finished games to rank on the leaderboard.

  These insert results directly, without going through the `TpRacer.Games`
  context, so tests can use exact `play_ms` and `ranking` values. For games
  created through the context, see `TpRacer.GamesFixtures`.
  """

  alias TpRacer.Games.Game
  alias TpRacer.Games.GamePlayer
  alias TpRacer.Repo

  @doc """
  Inserts a game with the given players.

  `players` is a list of `{user, stats}`, where `stats` is a map with
  `play_ms`, `characters_typed`, `errors` and `ranking`, or `nil` for a
  player who didn't finish. `errors` defaults to `0` when omitted.

      game_with_players_fixture([{alice, %{play_ms: 60_000, characters_typed: 250, ranking: 1}}])
  """
  def game_with_players_fixture(players, attrs \\ %{}) do
    game =
      Repo.insert!(struct!(Game, Map.merge(%{word_count: 50, character_count: 250}, attrs)))

    for {user, stats} <- players do
      stats = stats || %{play_ms: nil, characters_typed: nil, errors: nil, ranking: nil}
      stats = Map.put_new(stats, :errors, 0)
      Repo.insert!(struct!(GamePlayer, Map.merge(stats, %{game_id: game.id, user_id: user.id})))
    end

    game
  end
end

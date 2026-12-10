defmodule TpRacer.GamesFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `TpRacer.Games` context.
  """

  import Ecto.Query

  alias TpRacer.Games
  alias TpRacer.Games.{Game, GamePlayer}
  alias TpRacer.Repo

  def valid_game_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{word_count: 25, character_count: 150})
  end

  @doc """
  Creates a game with the scoped user joined (not started, unfinished).
  """
  def game_fixture(scope, attrs \\ %{}) do
    {:ok, game} = Games.create_game(scope, valid_game_attributes(attrs))
    game
  end

  @doc """
  Creates a game with the scoped user joined and starts it.
  """
  def started_game_fixture(scope, attrs \\ %{}) do
    {:ok, game} = Games.start_game(scope, game_fixture(scope, attrs))
    game
  end

  @doc """
  Sets a game's `start_time` to `ms` milliseconds ago, as if the race
  started that long ago. Works on games that have not been started yet.
  """
  def backdate_game(%Game{id: id}, ms) do
    {1, _} =
      Repo.update_all(from(g in Game, where: g.id == ^id),
        set: [start_time: DateTime.add(DateTime.utc_now(), -ms, :millisecond)]
      )

    Repo.get!(Game, id)
  end

  @doc """
  Creates a game the scoped user has finished, with an exact result.

  `Games.finish_game/3` measures `play_ms` on the server clock, so it cannot
  produce exact values; this writes the result directly instead. It is for
  tests of reading results. Test `finish_game/3` itself through the context.
  """
  def finished_game_fixture(scope, game_attrs \\ %{}, result_attrs \\ %{}) do
    game = started_game_fixture(scope, game_attrs)

    result =
      Enum.into(result_attrs, %{play_ms: 30_000, ranking: 1, characters_typed: 160, errors: 0})

    {1, _} =
      Repo.update_all(
        from(gp in GamePlayer, where: gp.game_id == ^game.id and gp.user_id == ^scope.user.id),
        set: Map.to_list(result)
      )

    game
  end
end

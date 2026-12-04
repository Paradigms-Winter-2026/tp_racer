defmodule TpRacer.GamesFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `TpRacer.Games` context.
  """

  alias TpRacer.Games

  def valid_game_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{word_count: 25, character_count: 150})
  end

  @doc """
  Creates a game with the scoped user joined (unfinished).
  """
  def game_fixture(scope, attrs \\ %{}) do
    {:ok, game} = Games.create_game(scope, valid_game_attributes(attrs))
    game
  end

  @doc """
  Creates a game the scoped user has finished.
  """
  def finished_game_fixture(scope, game_attrs \\ %{}, result_attrs \\ %{}) do
    game = game_fixture(scope, game_attrs)

    {:ok, _player} =
      Games.finish_game(
        scope,
        game,
        Enum.into(result_attrs, %{play_ms: 30_000, ranking: 1, characters_typed: 160})
      )

    game
  end
end

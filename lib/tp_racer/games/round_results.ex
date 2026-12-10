defmodule TpRacer.Games.RoundResults do
  @moduledoc """
  Turns everyone in a finished round into placements and results to save.

  Each entry is a map for one player:

      %{name: "Ben", user_id: 7, play_ms: 30_000, characters_typed: 160, errors: 4}

  Guests have a `nil` `user_id`. Players who didn't finish have a `nil`
  `play_ms`.
  """

  @doc """
  Ranks everyone in the round, guests included, fastest first.

  Returns the same maps with `:ranking` added. Equal times share a ranking and
  the next one is skipped (1, 2, 2, 4). Players who didn't finish come last with
  a `nil` ranking.
  """
  def rank_players(players) do
    players
    # `nil` sorts after any number, so non-finishers end up last
    |> Enum.sort_by(& &1.play_ms)
    |> Enum.with_index(1)
    |> Enum.map_reduce({nil, nil}, fn {player, position}, {prev_time, prev_ranking} ->
      ranking = ranking_for(player.play_ms, position, prev_time, prev_ranking)

      {Map.put(player, :ranking, ranking), {player.play_ms, ranking}}
    end)
    |> elem(0)
  end

  @doc """
  Returns the results to save: logged-in players only, keeping the ranking they
  earned against everyone, guests included.

  Players who didn't finish have `play_ms`, `characters_typed`, `errors` and
  `ranking` all `nil`, as the database requires.
  """
  def to_save(players) do
    players
    |> rank_players()
    |> Enum.reject(&is_nil(&1.user_id))
    |> Enum.map(&clear_unfinished/1)
  end

  # The `nil` check comes first so two non-finishers don't count as a tie
  defp ranking_for(time, position, prev_time, prev_ranking) do
    cond do
      is_nil(time) -> nil
      time == prev_time -> prev_ranking
      true -> position
    end
  end

  defp clear_unfinished(%{play_ms: nil} = player),
    do: %{player | characters_typed: nil, errors: nil}

  defp clear_unfinished(player), do: player
end

defmodule TpRacer.Games.Leaderboard do
  @moduledoc """
  Player leaderboard.

  Rules:

    * A game_players row only counts once the player finished (`play_ms` is not
      null). Unfinished rows behave as if they don't exist.
    * Average WPM is net WPM pooled over all of the player's finished games:
      total correct characters typed / total minutes / 5, where a word is 5
      characters. "Correct" excludes `errors` (wrong keystrokes among
      `characters_typed`; a wrong word still advances instead of trapping the
      player, so `characters_typed` alone can't tell correct from wrong).
    * Average accuracy is pooled the same way: total correct characters typed
      / total characters typed (as a percentage).
    * A win is a finished game with `ranking = 1` in which at least 2 players
      finished. Single-finisher games still count for WPM and accuracy.
  """

  import Ecto.Query

  alias TpRacer.Games.GamePlayer
  alias TpRacer.Repo

  # Doubles as the tiebreak order after the chosen sort column.
  @sort_fields [:avg_wpm, :wins, :avg_accuracy]

  @type sort_field :: :avg_wpm | :avg_accuracy | :wins
  @type row :: %{
          rank: pos_integer(),
          username: String.t(),
          avg_wpm: float(),
          avg_accuracy: float(),
          wins: non_neg_integer()
        }

  @doc """
  Lists all eligible players ordered by `sort`, best first, with their rank (1-based position in that order).

  If the sorted column is a tie, use the other two columns for tiebreaking. Username is used as a last resort if all columns are tied.
  """
  @spec list_players(sort_field()) :: [row()]
  def list_players(sort \\ :avg_wpm) when sort in @sort_fields do
    order =
      [sort | @sort_fields]
      |> Enum.uniq()
      |> Enum.map(&{:desc, dynamic([s], field(s, ^&1))})
      |> then(&(&1 ++ [{:asc, dynamic([s], s.username)}]))

    from(s in subquery(stats_query()), order_by: ^order)
    |> Repo.all()
    |> Enum.with_index(1)
    |> Enum.map(fn {row, rank} -> Map.put(row, :rank, rank) end)
  end

  defp stats_query do
    from gp in GamePlayer,
      join: u in assoc(gp, :user),
      left_join: m in subquery(multiplayer_games_query()),
      on: m.game_id == gp.game_id,
      where: not is_nil(gp.play_ms),
      group_by: [u.id, u.username],
      select: %{
        username: u.username,
        # (correct chars / 5) words / (ms / 60000) minutes == correct * 12000 / ms
        avg_wpm:
          type(
            fragment(
              "COALESCE(SUM(? - ?) * 12000.0 / NULLIF(SUM(?), 0), 0)",
              gp.characters_typed,
              gp.errors,
              gp.play_ms
            ),
            :float
          ),
        avg_accuracy:
          type(
            fragment(
              "COALESCE(SUM(? - ?) * 100.0 / NULLIF(SUM(?), 0), 0)",
              gp.characters_typed,
              gp.errors,
              gp.characters_typed
            ),
            :float
          ),
        wins: filter(count(gp.game_id), gp.ranking == 1 and not is_nil(m.game_id))
      }
  end

  # Games in which at least 2 players finished. At most one row per game, so
  # joining it never duplicates game_players rows.
  defp multiplayer_games_query do
    from gp in GamePlayer,
      where: not is_nil(gp.play_ms),
      group_by: gp.game_id,
      having: count(gp.user_id) >= 2,
      select: %{game_id: gp.game_id}
  end
end

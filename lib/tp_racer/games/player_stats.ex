defmodule TpRacer.Games.PlayerStats do
  @moduledoc """
  Stats for a single player, as shown on their stats page.

  Rules:

    * Unfinished games (`play_ms` is null) count as started and are listed with
      `nil` wpm, raw and accuracy. They don't count as completed and add
      nothing to time typing.
    * A finished game with zero play time or zero characters typed gets `0.0`
      stats instead of dividing by zero.
    * Game dates and times are UTC.
  """

  import Ecto.Query

  alias TpRacer.Accounts.User
  alias TpRacer.Games.GamePlayer
  alias TpRacer.Repo

  @type game :: %{
          wpm: float() | nil,
          raw: float() | nil,
          accuracy: float() | nil,
          dt: %{date: String.t(), time: String.t()}
        }

  @type t :: %{
          user_name: String.t(),
          tests_started: non_neg_integer(),
          tests_completed: non_neg_integer(),
          time_typing: String.t(),
          games: [game()]
        }

  @doc """
  Gets the stats of the user with the given username (case-insensitive).

  `time_typing` is formatted as `HH:MM:SS`. `games` lists every game the
  player started, newest first, with `dt` as UTC `date` (`YYYY-MM-DD`) and
  `time` (`HH:MM`) strings.

  Raises `Ecto.NoResultsError` if there is no such user.
  """
  @spec get_by_username!(String.t()) :: t()
  def get_by_username!(username) do
    user = Repo.get_by!(User, username: username)
    summary = summary(user.id)

    %{
      user_name: user.username,
      tests_started: summary.tests_started,
      tests_completed: summary.tests_completed,
      time_typing: format_duration(summary.time_typing_ms),
      games: games(user.id)
    }
  end

  defp summary(user_id) do
    from(gp in GamePlayer,
      where: gp.user_id == ^user_id,
      select: %{
        tests_started: count(gp.game_id),
        tests_completed: filter(count(gp.game_id), not is_nil(gp.play_ms)),
        time_typing_ms: coalesce(sum(gp.play_ms), 0)
      }
    )
    |> Repo.one()
  end

  defp games(user_id) do
    from(gp in GamePlayer,
      join: g in assoc(gp, :game),
      where: gp.user_id == ^user_id,
      order_by: [desc: g.start_time, desc: g.id],
      select: %{
        start_time: g.start_time,
        character_count: g.character_count,
        play_ms: gp.play_ms,
        characters_typed: gp.characters_typed
      }
    )
    |> Repo.all()
    |> Enum.map(&game_row/1)
  end

  defp game_row(%{play_ms: nil} = game) do
    %{wpm: nil, raw: nil, accuracy: nil, dt: datetime(game.start_time)}
  end

  defp game_row(game) do
    %{
      wpm: per_minute(game.character_count, game.play_ms),
      raw: per_minute(game.characters_typed, game.play_ms),
      accuracy: percent(game.character_count, game.characters_typed),
      dt: datetime(game.start_time)
    }
  end

  # (chars / 5) words / (ms / 60000) minutes == chars * 12000 / ms
  defp per_minute(_chars, 0), do: 0.0
  defp per_minute(chars, play_ms), do: chars * 12_000 / play_ms

  defp percent(_game_chars, 0), do: 0.0
  defp percent(game_chars, typed), do: game_chars * 100 / typed

  defp datetime(start_time) do
    %{
      date: Calendar.strftime(start_time, "%Y-%m-%d"),
      time: Calendar.strftime(start_time, "%H:%M")
    }
  end

  # Not a `Time`: the total over many games can pass 24 hours.
  defp format_duration(ms) do
    seconds = div(ms, 1000)

    [div(seconds, 3600), rem(div(seconds, 60), 60), rem(seconds, 60)]
    |> Enum.map_join(":", &(&1 |> Integer.to_string() |> String.pad_leading(2, "0")))
  end
end

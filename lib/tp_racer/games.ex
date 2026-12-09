defmodule TpRacer.Games do
  @moduledoc """
  The Games context.

  A `Game` is a single race (shared by every player in it). A `GamePlayer`
  is one user's participation in a game; its result fields are `nil` until
  that user finishes.
  """

  import Ecto.Query, warn: false
  alias TpRacer.Repo

  alias TpRacer.Accounts.Scope
  alias TpRacer.Games.{Game, GamePlayer}

  ## Reading

  @doc """
  Lists the games the scoped user has played, newest first, with their
  derived stats.

  `filter` is `"all"` (default), `"completed"` or `"incomplete"`, so it can
  be passed straight from form params. Any other value is treated as `"all"`.

  Each entry is a map:

      %{
        id: game_id,
        start_time: ~U[...],  # nil if the race never started
        word_count: 25,
        completed: true,
        ranking: 1,
        play_ms: 30_000,
        wpm: 62.0,       # nil when incomplete
        raw_wpm: 66.0,   # nil when incomplete
        accuracy: 93.9   # percentage, nil when incomplete
      }
  """
  def list_games(%Scope{user: user}, filter \\ "all") do
    from(gp in GamePlayer,
      join: g in assoc(gp, :game),
      where: gp.user_id == ^user.id,
      order_by: [desc: g.start_time, desc: g.id],
      select: %{
        id: g.id,
        start_time: g.start_time,
        word_count: g.word_count,
        character_count: g.character_count,
        play_ms: gp.play_ms,
        ranking: gp.ranking,
        characters_typed: gp.characters_typed
      }
    )
    |> filter_completed(filter)
    |> Repo.all()
    |> Enum.map(&put_derived_stats/1)
  end

  defp filter_completed(query, "completed"), do: where(query, [gp], not is_nil(gp.play_ms))
  defp filter_completed(query, "incomplete"), do: where(query, [gp], is_nil(gp.play_ms))
  defp filter_completed(query, _all), do: query

  defp put_derived_stats(%{play_ms: nil} = row) do
    row
    |> Map.drop([:character_count, :characters_typed])
    |> Map.merge(%{completed: false, wpm: nil, raw_wpm: nil, accuracy: nil})
  end

  defp put_derived_stats(row) do
    minutes = row.play_ms / 60_000

    row
    |> Map.drop([:character_count, :characters_typed])
    |> Map.merge(%{
      completed: true,
      wpm: row.character_count / 5 / minutes,
      raw_wpm: row.characters_typed / 5 / minutes,
      accuracy: row.character_count * 100 / row.characters_typed
    })
  end

  @doc """
  Returns aggregate stats for the scoped user:

      %{tests_started: 12, tests_completed: 9, time_typing_ms: 270_000}

  Only completed games record a play time, so `time_typing_ms` covers
  completed games only.
  """
  def user_stats(%Scope{user: user}) do
    from(gp in GamePlayer,
      where: gp.user_id == ^user.id,
      select: %{
        tests_started: count(),
        tests_completed: count(gp.play_ms),
        time_typing_ms: coalesce(sum(gp.play_ms), 0)
      }
    )
    |> Repo.one()
  end

  @doc """
  Gets a game by id. Raises if it does not exist.
  """
  def get_game!(id), do: Repo.get!(Game, id)

  ## Writing

  @doc """
  Creates a game and joins the scoped user to it.

      iex> create_game(scope, %{word_count: 25, character_count: 140})
      {:ok, %Game{}}
  """
  def create_game(%Scope{} = scope, attrs) do
    Repo.transact(fn ->
      with {:ok, game} <- %Game{} |> Game.changeset(attrs) |> Repo.insert(),
           {:ok, _player} <- join_game(scope, game) do
        {:ok, game}
      end
    end)
  end

  @doc """
  Joins the scoped user to an existing game. The user's result stays empty
  until `finish_game/3` is called.
  """
  def join_game(%Scope{user: user}, %Game{id: game_id}) do
    %GamePlayer{game_id: game_id, user_id: user.id}
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.unique_constraint([:game_id, :user_id], name: :game_players_pkey)
    |> Ecto.Changeset.foreign_key_constraint(:game_id)
    |> Repo.insert()
  end

  @doc """
  Starts the race: sets the game's `start_time` to now, on the app server's
  clock (the same clock `finish_game/3` reads). Time spent before this, such
  as waiting in the lobby, is not counted towards anyone's `play_ms`.

  Only a player who joined the game can start it, and a game starts once.

  Returns `{:ok, game}` and sets start_time if it was previously nil,
  or `{:error, :not_found}` if the scoped user has not joined the game,
  or `{:error, :already_started}` if the game is has already started.
  """
  def start_game(%Scope{user: user}, %Game{id: game_id}) do
    joined? =
      from(gp in GamePlayer, where: gp.game_id == ^game_id and gp.user_id == ^user.id)
      |> Repo.exists?()

    if joined? do
      # Only accept a start time if it was previously nil to ensure atomaticity.
      # If two players start the game at the same time, only one update wins and the
      # other sees :already_started.
      from(g in Game, where: g.id == ^game_id and is_nil(g.start_time), select: g)
      |> Repo.update_all(set: [start_time: DateTime.utc_now()])
      |> case do
        {1, [game]} -> {:ok, game}
        {0, []} -> {:error, :already_started}
      end
    else
      {:error, :not_found}
    end
  end

  @doc """
  Records the scoped user's result for a game they joined.

  `attrs` holds only `:characters_typed`. Everything timing-related is
  derived on the server and any client-supplied value is ignored:

    * `play_ms` is the time from the game's `start_time` until the finish
      reaches the server, measured on the app server's clock (which also
      sets `start_time` in `start_game/2`).
    * `ranking` is the order in which finishes reach the server (the first
      player to finish gets 1). Since every player is timed from the same
      `start_time`, this is also the order of `play_ms`.

  Finishes for the same game are serialized by locking the game row, so two
  players cannot get the same ranking.

  Returns `{:error, :not_found}` if the user never joined the game,
  `{:error, :not_started}` if the game has not been started with
  `start_game/2`, or `{:error, :already_finished}` if their result was
  already recorded.

  Recorded results are immutable: the database also rejects overwriting one
  (see the `game_players_result_immutable` trigger).
  """
  def finish_game(%Scope{user: user}, %Game{id: game_id}, attrs) do
    Repo.transact(fn ->
      # Locks the game so concurrent finishes are serialized (rankings stay
      # unique). The clock is read after the lock is held to ensure
      # finish order and play_ms order agree.
      game = Repo.one!(from g in Game, where: g.id == ^game_id, lock: "FOR UPDATE")

      case Repo.get_by(GamePlayer, game_id: game_id, user_id: user.id) do
        nil ->
          {:error, :not_found}

        %GamePlayer{} when is_nil(game.start_time) ->
          {:error, :not_started}

        %GamePlayer{play_ms: recorded} when not is_nil(recorded) ->
          {:error, :already_finished}

        %GamePlayer{} = player ->
          %GamePlayer{player | game: game}
          |> GamePlayer.result_changeset(
            attrs,
            elapsed_ms(game.start_time),
            finished_count(game_id) + 1
          )
          |> Repo.update()
      end
    end)
  end

  # Calculates the elapsed time since the start time.
  # Rounds up so a finish always counts as at least 1 ms.
  defp elapsed_ms(start_time) do
    DateTime.utc_now() |> DateTime.diff(start_time, :microsecond) |> Kernel./(1000) |> ceil()
  end

  # Counts the players who have finished a game.
  defp finished_count(game_id) do
    Repo.aggregate(
      from(gp in GamePlayer, where: gp.game_id == ^game_id and not is_nil(gp.play_ms)),
      :count
    )
  end
end

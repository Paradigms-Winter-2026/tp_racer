defmodule TpRacer.Games do
  @moduledoc """
  The Games context.

  A `Game` is a single race (shared by every player in it). A `GamePlayer`
  is one user's participation in a game; its result fields are `nil` until
  that user finishes.

  Rooms (`TpRacer.Games.Room`) live in memory: `create_room/1` opens one, and
  a room saves each finished round with `save_round/2`, for logged-in players
  only.
  """

  import Ecto.Query, warn: false
  alias TpRacer.Repo

  alias TpRacer.Accounts.Scope
  alias Ecto.Multi
  alias TpRacer.Games.{Game, GamePlayer, Player, RoomSupervisor, RoundResults}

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
        characters_typed: gp.characters_typed,
        errors: gp.errors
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
    |> Map.drop([:character_count, :characters_typed, :errors])
    |> Map.merge(%{completed: false, wpm: nil, raw_wpm: nil, accuracy: nil})
  end

  defp put_derived_stats(row) do
    minutes = row.play_ms / 60_000
    # A wrong word still advances (see `Progress.submit_word/2`), so
    # characters_typed can be less than character_count: base wpm/accuracy
    # on what was actually typed correctly, not on the target text's length.
    correct = max(row.characters_typed - row.errors, 0)

    row
    |> Map.drop([:character_count, :characters_typed, :errors])
    |> Map.merge(%{
      completed: true,
      wpm: correct / 5 / minutes,
      raw_wpm: row.characters_typed / 5 / minutes,
      accuracy: correct * 100 / max(row.characters_typed, 1)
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

  ## Rooms

  @doc """
  Opens a new room hosted by `host` (a `TpRacer.Games.Player`).

  Returns `{:ok, invite_code}`, which players use to join the room, or
  `{:error, reason}` if the room couldn't be started (e.g. `:no_code_available`).
  """
  def create_room(%Player{} = host), do: RoomSupervisor.open_room(host.id)

  @doc """
  Saves a finished round for the logged-in players in it.

  `game_attrs` describes the round: `:word_count` and `:character_count`
  (and optionally `:start_time`).

  `players` is everyone who was in the round, guests included, as maps like
  `%{name: "Ben", user_id: 7, play_ms: 30_000, characters_typed: 160}`. Players
  who did not finish have a `nil` `play_ms`. Guests are used for ranking but
  never saved, since they have no account to attach results to.

  The game and its player rows are saved in one transaction, so a failure
  leaves nothing half-written. Returns `{:ok, game}`, or `{:ok, nil}` when no
  one in the round was logged in (nothing worth saving), or
  `{:error, changeset}` if the game attrs are invalid.
  """
  def save_round(game_attrs, players) do
    case RoundResults.to_save(players) do
      [] -> {:ok, nil}
      rows -> insert_round(game_attrs, rows)
    end
  end

  defp insert_round(game_attrs, rows) do
    Multi.new()
    |> Multi.insert(:game, round_changeset(game_attrs))
    |> Multi.run(:game_players, fn repo, %{game: game} ->
      entries = Enum.map(rows, &game_player_entry(game, &1))
      {count, _} = repo.insert_all(GamePlayer, entries)
      {:ok, count}
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{game: game}} -> {:ok, game}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  # Rooms time the race themselves, so a saved round brings its own start_time.
  # `Game.changeset/2` doesn't accept one: `create_game/2` may be given a
  # player's attrs, and `start_game/2` sets it on the server instead.
  defp round_changeset(game_attrs) do
    %Game{}
    |> Game.changeset(game_attrs)
    |> Ecto.Changeset.cast(game_attrs, [:start_time])
  end

  # `GamePlayer` has a composite primary key, so we use `insert_all` rather
  # than building structs one at a time.
  defp game_player_entry(game, row) do
    %{
      game_id: game.id,
      user_id: row.user_id,
      play_ms: row.play_ms,
      ranking: row.ranking,
      characters_typed: row.characters_typed,
      errors: row.errors
    }
  end

  @doc "Returns the saved results of `game`, best ranking first."
  def list_game_players(%Game{id: game_id}) do
    Repo.all(
      from gp in GamePlayer,
        where: gp.game_id == ^game_id,
        # Unfinished players have a nil ranking; Postgres sorts nulls last
        order_by: [asc: gp.ranking, asc: gp.user_id]
    )
  end
end

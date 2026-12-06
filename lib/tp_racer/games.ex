defmodule TpRacer.Games do
  @moduledoc """
  Public API for games: opening rooms and saving finished rounds.

  Rooms live in memory (see `TpRacer.Games.Room`). Only finished rounds are
  written to the database, and only for logged-in players.
  """

  import Ecto.Query, only: [from: 2]

  alias Ecto.Multi
  alias TpRacer.Games.{Game, GamePlayer, Player, RoomSupervisor, RoundResults}
  alias TpRacer.Repo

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
    |> Multi.insert(:game, Game.changeset(%Game{}, game_attrs))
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

  # `GamePlayer` has a composite primary key, so we use `insert_all` rather
  # than building structs one at a time.
  defp game_player_entry(game, row) do
    %{
      game_id: game.id,
      user_id: row.user_id,
      play_ms: row.play_ms,
      ranking: row.ranking,
      characters_typed: row.characters_typed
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

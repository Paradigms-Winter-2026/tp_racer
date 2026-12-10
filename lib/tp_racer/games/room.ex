# Verify Supervisor creates/autoclose room
#
# docker compose exec web iex -S mix
#
# ### Room start
#
# alias TpRacer.Games.{Player, Room, RoomSupervisor}
# {:ok, code} = RoomSupervisor.open_room(1)
# Room.exists?(code)    # => true
# wait 60 seconds
# Room.exists?(code)    # => false
#
#
# ### Guest/Account join
#
# me = Player.guest("abc2xyz", "bread")
# dude = Player.from_user(%{id: 7, email: "dude@example.com"})
# {:ok, code} = RoomSupervisor.open_room(me.id)
# Room.join(code, me)
# friend = spawn(fn -> Process.sleep(:infinity) end)
# Room.join(code, dude, friend)
# Room.snapshot(code).players
# => [%{guest: true, id: "guest:abc2xyz", name: "bread"},
#     %{guest: false, id: "user:7", name: "dude"}]
# Room.leave(code)
# => "user:7"
# Room.snapshot(code).host_id
#
#
# ### Test PubSubs
#
# me = Player.guest("abc123", "bread")
# dude = Player.guest("xyz789", "dough")
# {:ok, code} = RoomSupervisor.open_room(me.id)
# Room.subscribe(code)
# Room.join(code, me)
# friend = spawn(fn -> Process.sleep(:infinity) end)
# Room.join(code, dude, friend)
# flush()
# two {:room_updated, %{...}} messages: one with 1 player, one with 2
#
# Process.exit(friend, :kill)
# flush()
# one {:room_updated, ...} with just you

defmodule TpRacer.Games.Room do
  @moduledoc """
  Single typing room addressed by invite code

  Players join (LiveView process), Room monitors connection, closing tab
  is the same as leaving. If host leaves, oldest player promotes to host.
  No players and the room will close itself

  Changes are broadcast on `"room:<code>"` as `{:room_updated, snapshot}`.
  """

  # Temporary: a crashed room would come back empty under the same code,
  # and its players wouldn't know they need to rejoin.
  use GenServer, restart: :temporary
  require Logger
  alias TpRacer.Games
  alias TpRacer.Games.{Player, Words}

  @registry TpRacer.Games.RoomRegistry
  @pubsub TpRacer.PubSub
  @empty_timeout_ms 60_000
  @max_players 8
  @word_counts [10, 25, 50, 100]
  @countdown_ms 3_000
  # Once someone finishes, everyone else has this long before the round ends
  @finish_grace_ms 30_000
  # A round ends anyway after the time this WPM would need, even if no one finishes
  @slowest_wpm 10

  # status is one of :lobby, :countdown, :racing, :finished
  defstruct code: nil,
            host_id: nil,
            players: %{},
            rankings: [],
            status: :lobby,
            word_count: 25,
            words: [],
            started_at: nil,
            # Players who left during the current round, by id, saved as DNF
            # unless they finished first. They can rejoin until the round ends.
            left: %{},
            # Identifies the current round, so timers from an earlier round are ignored
            round: nil,
            countdown_ms: @countdown_ms,
            finish_grace_ms: @finish_grace_ms

  # Client API
  @doc "Starts a room. Use `RoomSupervisor.open_room/2` instead"
  def start_link(opts) do
    code = Keyword.fetch!(opts, :code)
    GenServer.start_link(__MODULE__, opts, name: via(code))
  end

  @doc "Returns `true` when a room with `code` is open"
  def exists?(code), do: Registry.lookup(@registry, code) != []

  @doc "Subscribes the caller to the room's broadcasts"
  def subscribe(code), do: Phoenix.PubSub.subscribe(@pubsub, topic(code))

  @doc "Adds a `player` as `pid` (default is the caller) and returns the room snapshot"
  def join(code, %Player{} = player, pid \\ self()), do: call(code, {:join, player, pid})

  @doc "Removes the player represented by `pid` (default is the caller)"
  def leave(code, pid \\ self()), do: cast(code, {:leave, pid})

  @doc "Returns the current state of the room"
  def snapshot(code), do: call(code, :snapshot)

  @doc "sets how many words the next round has (10/25/50/100)"
  def set_word_count(code, count, pid \\ self()), do: call(code, {:set_word_count, count, pid})

  @doc """
  picks the words and starts a 3s countdown, then the race begins
  """
  def start_round(code, pid \\ self()), do: call(code, {:start_round, pid})

  defp via(code), do: {:via, Registry, {@registry, code}}

  defp topic(code), do: "room:" <> code

  defp call(code, message) do
    GenServer.call(via(code), message)
  catch
    :exit, _ -> {:error, :not_found}
  end

  defp cast(code, message), do: GenServer.cast(via(code), message)

  @doc "Marks finished players and preserves their finish order"
  # added stats which is :wpm, :play_ms, :characters_typed, :errors
  def finish(code, player_id, stats) do
    call(code, {:finish, player_id, stats})
  end

  @doc "Updates a player's progression and WPM"
  def report_progress(code, player_id, progress, wpm \\ 0) do
    cast(code, {:report_progress, player_id, progress, wpm})
  end

  # Server implementation
  @impl true
  def init(opts) do
    state = %__MODULE__{
      code: Keyword.fetch!(opts, :code),
      host_id: Keyword.fetch!(opts, :host_id),
      # Shorter timings can be passed in, e.g. by tests
      countdown_ms: Keyword.get(opts, :countdown_ms, @countdown_ms),
      finish_grace_ms: Keyword.get(opts, :finish_grace_ms, @finish_grace_ms)
    }

    # Host needs to join; close room if no one does
    Process.send_after(self(), :close_if_empty, @empty_timeout_ms)
    Logger.info("room #{state.code} opened")
    {:ok, state}
  end

  @impl true
  def handle_call({:join, player, pid}, _from, state) do
    cond do
      Map.has_key?(state.players, player.id) ->
        # Same user again, swap for new pid
        state = replace_pid(state, player.id, pid)
        {:reply, {:ok, to_snapshot(state)}, state}

      # Back after a dropped connection (e.g. a LiveView reconnecting):
      # rejoin the round in progress with the progress they had
      state.status in [:countdown, :racing] and Map.has_key?(state.left, player.id) ->
        {entry, left} = Map.pop(state.left, player.id)
        entry = %{entry | pid: pid, monitor: Process.monitor(pid)}

        state =
          %{state | players: Map.put(state.players, player.id, entry), left: left}
          |> recompute_rankings()

        Logger.info("#{player.name} rejoined room #{state.code}")
        broadcast_update(state)
        {:reply, {:ok, to_snapshot(state)}, state}

      # block new players if the race is going on
      state.status in [:countdown, :racing] ->
        {:reply, {:error, :round_in_progress}, state}

      map_size(state.players) >= @max_players ->
        {:reply, {:error, :room_full}, state}

      true ->
        entry = %{
          name: player.name,
          user_id: player.user_id,
          pid: pid,
          monitor: Process.monitor(pid),
          joined: System.unique_integer([:monotonic]),
          progress: 0,
          wpm: 0,
          finished_at: nil,
          play_ms: nil,
          characters_typed: nil,
          errors: nil
        }

        state =
          %{state | players: Map.put(state.players, player.id, entry)}
          |> promote_host()

        Logger.info("#{player.name} joined room #{state.code}")
        broadcast_update(state)
        {:reply, {:ok, to_snapshot(state)}, state}
    end
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    {:reply, to_snapshot(state), state}
  end

  # host can only change word count
  @impl true
  def handle_call({:set_word_count, count, pid}, _from, state) do
    cond do
      not host?(state, pid) ->
        {:reply, {:error, :not_host}, state}

      state.status not in [:lobby, :finished] ->
        {:reply, {:error, :bad_state}, state}

      count not in @word_counts ->
        {:reply, {:error, :invalid_word_count}, state}

      true ->
        state = %{state | word_count: count}
        broadcast_update(state)
        {:reply, {:ok, to_snapshot(state)}, state}
    end
  end

  # resets everybody in the room and only starts if the state is :lobby or :finished
  @impl true
  def handle_call({:start_round, pid}, _from, state) do
    cond do
      not host?(state, pid) ->
        {:reply, {:error, :not_host}, state}

      state.status not in [:lobby, :finished] ->
        {:reply, {:error, :bad_state}, state}

      true ->
        players =
          Map.new(state.players, fn {id, player} ->
            {id,
             %{
               player
               | progress: 0,
                 wpm: 0,
                 finished_at: nil,
                 play_ms: nil,
                 characters_typed: nil,
                 errors: nil
             }}
          end)

        state = %{
          state
          | status: :countdown,
            players: players,
            rankings: [],
            left: %{},
            round: make_ref(),
            words: Words.random(state.word_count),
            # Same clock as Progress, so Progress.new(words, started_at) ignores early typing
            started_at: System.system_time(:millisecond) + state.countdown_ms
        }

        Process.send_after(self(), :start_racing, state.countdown_ms)
        Logger.info("room #{state.code} round starting")
        broadcast_update(state)
        {:reply, {:ok, to_snapshot(state)}, state}
    end
  end

  # only counts a finish if the previous state was :racing
  @impl true
  def handle_call({:finish, _player_id, _stats}, _from, %{status: status} = state)
      when status != :racing do
    {:reply, {:error, :not_racing}, state}
  end

  def handle_call({:finish, player_id, stats}, _from, state) do
    case Map.get(state.players, player_id) do
      nil ->
        {:reply, {:error, :player_not_found}, state}

      %{finished_at: finished_at} when not is_nil(finished_at) ->
        {:reply, {:ok, to_snapshot(state)}, state}

      player ->
        # The first finish starts the countdown for everyone else
        if not anyone_finished?(state) do
          Process.send_after(self(), {:end_round, state.round}, state.finish_grace_ms)
        end

        finished_at = System.unique_integer([:monotonic])

        updated = %{
          player
          | progress: 100,
            wpm: stats.wpm,
            play_ms: stats.play_ms,
            characters_typed: stats.characters_typed,
            errors: stats.errors,
            finished_at: finished_at
        }

        players = Map.put(state.players, player_id, updated)

        state =
          %{state | players: players}
          |> recompute_rankings()
          |> maybe_end_round()

        broadcast_update(state)
        {:reply, {:ok, to_snapshot(state)}, state}
    end
  end

  @impl true
  def handle_cast({:leave, pid}, state) do
    case find_player_by(state, :pid, pid) do
      nil -> {:noreply, state}
      player_id -> state |> remove_player(player_id) |> continue_or_stop()
    end
  end

  # skips any :report_progress calls if they aren't in racing sate
  @impl true
  def handle_cast({:report_progress, _player_id, _progress, _wpm}, %{status: status} = state)
      when status != :racing do
    {:noreply, state}
  end

  def handle_cast({:report_progress, player_id, progress, wpm}, state) do
    case Map.get(state.players, player_id) do
      %{finished_at: nil} = player ->
        updated = %{player | progress: progress, wpm: wpm}
        state = %{state | players: Map.put(state.players, player_id, updated)}
        broadcast_update(state)
        {:noreply, state}

      _ ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_info(:close_if_empty, state) do
    if map_size(state.players) == 0 do
      Logger.info("room #{state.code} stopped")
      {:stop, :normal, state}
    else
      {:noreply, state}
    end
  end

  # changes state to :racing and starts the typing phase
  @impl true
  def handle_info(:start_racing, %{status: :countdown} = state) do
    state = %{state | status: :racing}
    Process.send_after(self(), {:end_round, state.round}, round_limit_ms(state.word_count))
    broadcast_update(state)
    {:noreply, state}
  end

  def handle_info(:start_racing, state), do: {:noreply, state}

  # Time's up (see @finish_grace_ms and @slowest_wpm): players still typing don't finish
  def handle_info({:end_round, round}, %{status: :racing, round: round} = state) do
    state = end_round(state)
    broadcast_update(state)
    {:noreply, state}
  end

  # From a round that has already ended
  def handle_info({:end_round, _round}, state), do: {:noreply, state}

  @impl true
  def handle_info({:DOWN, reference, :process, _pid, _reason}, state) do
    case find_player_by(state, :monitor, reference) do
      nil -> {:noreply, state}
      player_id -> state |> remove_player(player_id) |> continue_or_stop()
    end
  end

  defp replace_pid(state, player_id, pid) do
    player = Map.fetch!(state.players, player_id)
    Process.demonitor(player.monitor, [:flush])
    player = %{player | pid: pid, monitor: Process.monitor(pid)}
    %{state | players: Map.put(state.players, player_id, player)}
  end

  defp remove_player(state, player_id) do
    {player, players} = Map.pop(state.players, player_id)
    Process.demonitor(player.monitor, [:flush])
    Logger.info("#{player.name} left room #{state.code}")

    # storing all players who left to know who didnt finish
    left =
      if state.status in [:countdown, :racing] do
        Map.put(state.left, player_id, player)
      else
        state.left
      end

    %{state | players: players, left: left}
    |> promote_host()
    |> recompute_rankings()
    |> maybe_end_round()
  end

  # Ends the race when everyone still in the room has finished. That includes
  # everyone having left, so results of players who finished and then left
  # are still saved.
  defp maybe_end_round(%{status: :racing} = state) do
    everyone_done? = Enum.all?(state.players, fn {_id, player} -> player.finished_at != nil end)

    if everyone_done?, do: end_round(state), else: state
  end

  defp maybe_end_round(state), do: state

  defp end_round(state) do
    Logger.info("room #{state.code} round finished")

    # A round no one finished has no results worth keeping
    if anyone_finished?(state), do: save_round(state)

    %{state | status: :finished}
  end

  defp anyone_finished?(state) do
    Enum.any?(Map.values(state.players) ++ Map.values(state.left), &(&1.finished_at != nil))
  end

  defp round_limit_ms(word_count), do: div(word_count * 60_000, @slowest_wpm)

  defp save_round(state) do
    game = %{
      # When the race began (after the countdown), on the same clock as play_ms
      start_time: DateTime.from_unix!(state.started_at, :millisecond),
      word_count: state.word_count,
      character_count: Words.character_count(state.words)
    }

    players =
      Enum.map(Map.values(state.players) ++ Map.values(state.left), fn player ->
        %{
          name: player.name,
          user_id: player.user_id,
          play_ms: player.play_ms,
          characters_typed: player.characters_typed,
          errors: player.errors
        }
      end)

    case Games.save_round(game, players) do
      {:ok, _game} ->
        :ok

      {:error, reason} ->
        Logger.error("room #{state.code} failed to save round: #{inspect(reason)}")
    end
  end

  defp continue_or_stop(state) do
    if map_size(state.players) == 0 do
      Process.send_after(self(), :close_if_empty, @empty_timeout_ms)
    end

    broadcast_update(state)
    {:noreply, state}
  end

  defp promote_host(state) do
    if Map.has_key?(state.players, state.host_id) or state.players == %{} do
      state
    else
      {host_id, _player} = Enum.min_by(state.players, fn {_id, player} -> player.joined end)
      %{state | host_id: host_id}
    end
  end

  defp find_player_by(state, key, value) do
    Enum.find_value(state.players, fn {player_id, player} ->
      if Map.fetch!(player, key) == value, do: player_id
    end)
  end

  # checks if the called pid is host
  defp host?(state, pid), do: find_player_by(state, :pid, pid) == state.host_id

  defp to_snapshot(state) do
    rank_by_id = Map.new(state.rankings, fn r -> {r.id, r.rank} end)

    %{
      code: state.code,
      host_id: state.host_id,
      status: state.status,
      word_count: state.word_count,
      words: state.words,
      started_at: state.started_at,
      rankings: state.rankings,
      players:
        state.players
        |> Enum.sort_by(fn {_id, player} -> player.joined end)
        |> Enum.map(fn {id, player} ->
          %{
            id: id,
            name: player.name,
            guest: player.user_id == nil,
            progress: player.progress,
            wpm: player.wpm,
            finished: player.finished_at != nil,
            rank: Map.get(rank_by_id, id),
            # Set once the player finishes, for the results screen
            play_ms: player.play_ms,
            characters_typed: player.characters_typed,
            errors: player.errors
          }
        end)
    }
  end

  defp recompute_rankings(state) do
    rankings =
      state.players
      |> Enum.filter(fn {_id, player} -> player.finished_at != nil end)
      |> Enum.sort_by(fn {_id, player} -> player.finished_at end)
      |> Enum.with_index(1)
      |> Enum.map(fn {{id, player}, rank} ->
        %{rank: rank, id: id, name: player.name, wpm: player.wpm}
      end)

    %{state | rankings: rankings}
  end

  defp broadcast_update(state), do: broadcast(state, {:room_updated, to_snapshot(state)})

  defp broadcast(state, message) do
    Phoenix.PubSub.broadcast(@pubsub, topic(state.code), message)
  end
end

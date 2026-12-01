# Verify Supervisor creates/autoclose room
#
# alias TpRacer.Games.{Room, RoomSupervisor}
# {:ok, code} = RoomSupervisor.open_room(1)
# Room.exists?(code)    # => true
# wait 60 seconds
# Room.exists?(code)    # => false
#
# {:ok, code} = RoomSupervisor.open_room(1)
# Room.join(code, %{id: 1, email: "bread@example.com"})
# friend = spawn(fn -> Process.sleep(:infinity) end)
# Room.join(code, %{id: 2, email: "dough@example.com"}, dough)
# Room.snapshot(code).players
# # => [%{id: 1, name: "bread"}, %{id: 2, name: "dough"}]
# Room.leave(code)
# Room.snapshot(code).host_id    # => 2   (dough became host)
# Process.exit(friend, :kill)
# Room.exists?(code)             # => false (last player left)

defmodule TpRacer.Games.Room do
  @moduledoc """
  Single typing room addressed by invite code

  Players join (LiveView process), Room monitors connection, closing tab
  is the same as leaving. If host leaves, oldest player promotes to host.
  No players and the room will close itself
  """

  # Temporary: a crashed room would come back empty under the same code,
  # and its players wouldn't know they need to rejoin.
  use GenServer, restart: :temporary
  require Logger

  @registry TpRacer.Games.RoomRegistry
  @empty_timeout_ms 60_000
  @max_players 8

  defstruct code: nil, host_id: nil, players: %{}

  # Client API
  @doc "Starts a room. Use `RoomSupervisor.open_room/2` instead"
  def start_link(opts) do
    code = Keyword.fetch!(opts, :code)
    GenServer.start_link(__MODULE__, opts, name: via(code))
  end

  @doc "Returns `true` when a room with `code` is open"
  def exists?(code), do: Registry.lookup(@registry, code) != []

  @doc "Adds a `user` as `pid` (default is the caller) and returns the room snapshot"
  def join(code, user, pid \\ self()), do: call(code, {:join, user, pid})

  @doc "Removes the player represented by `pid` (default is the caller)"
  def leave(code, pid \\ self()), do: call(code, {:leave, pid})

  @doc "Returns the current state of the room"
  def snapshot(code), do: call(code, :snapshot)

  defp via(code), do: {:via, Registry, {@registry, code}}

  defp call(code, message) do
    if exists?(code) do
      GenServer.call(via(code), message)
    else
      {:error, :not_found}
    end
  end

  defp cast(code, message), do: GenServer.cast(via(code), message)

  # Server implementation
  @impl true
  def init(opts) do
    state = %__MODULE__{
      code: Keyword.fetch!(opts, :code),
      host_id: Keyword.fetch!(opts, :host_id)
    }

    # Host needs to join; close room if no one does
    Process.send_after(self(), :close_if_empty, @empty_timeout_ms)
    Logger.info("room #{state.code} opened")
    {:ok, state}
  end

  @impl true
  def handle_call({:join, user, pid}, _from, state) do
    cond do
      Map.has_key?(state.players, user.id) ->
        # Same user again, swap for new pid
        state = replace_pid(state, user.id, pid)
        {:reply, {:ok, to_snapshot(state)}, state}

      map_size(state.players) >= @max_players ->
        {:reply, {:error, :room_full}, state}

      true ->
        player = %{
          name: display_name(user),
          pid: pid,
          monitor: Process.monitor(pid),
          joined: System.unique_integer([:monotonic])
        }

        state = %{state | players: Map.put(state.players, user.id, player)}
        Logger.info("#{player.name} joined room #{state.code}")
        {:reply, {:ok, to_snapshot(state)}, state}
    end
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    {:reply, to_snapshot(state), state}
  end

  @impl true
  def handle_cast({:leave, pid}, state) do
    case find_player_by(state, :pid, pid) do
      nil -> {:no_reply, state}
      user_id -> state |> remove_player(user_id) |> continue_or_stop()
    end
  end

  @impl true
  def handle_info(:close_if_empty, state) do
    continue_or_stop(state)
  end

  @impl true
  def handle_info({:DOWN, reference, :process, _pid, _reason}, state) do
    case find_player_by(state, :monitor, reference) do
      nil -> {:no_reply, state}
      user_id -> state |> remove_player(user_id) |> continue_or_stop()
    end
  end

  defp replace_pid(state, user_id, pid) do
    player = Map.fetch!(state.players, user_id)
    Process.demonitor(player.monitor, [:flush])
    player = %{player | pid: pid, monitor: Process.monitor(pid)}
    %{state | players: Map.put(state.players, user_id, player)}
  end

  defp remove_player(state, user_id) do
    {player, players} = Map.pop(state.players, user_id)
    Process.demonitor(player.monitor, [:flush])
    Logger.info("#{player.name} left room #{state.code}")
    promote_host(%{state | players: players})
  end

  defp continue_or_stop(state) do
    if map_size(state.players) == 0 do
      Logger.info("room #{state.code} stopped")
      {:stop, :normal, state}
    else
      {:noreply, state}
    end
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
    Enum.find_value(state.players, fn {user_id, player} ->
      if Map.fetch!(player, key) == value, do: user_id
    end)
  end

  # TODO: use `username` field when accounts have that
  defp display_name(user) do
    user.email
    |> String.spit("@")
    |> hd()
  end

  defp to_snapshot(state) do
    %{
      code: state.code,
      host_id: state.host_id,
      players:
        state.players
        |> Enum.sort_by(fn {_id, player} -> player.joined end)
        |> Enum.map(fn {id, player} -> %{id: id, name: player.name} end)
    }
  end
end

# Verify Supervisor creates/autoclose room
#
# alias TpRacer.Games.{Room, RoomSupervisor}
# {:ok, code} = RoomSupervisor.open_room(1)
# Room.exists?(code)    # => true
# wait 60 seconds
# Room.exists?(code)    # => false

defmodule TpRacer.Games.Room do
  @moduledoc """
  Single typing room addressed by invite code
  """

  # Temporary: a crashed room would come back empty under the same code,
  # and its players wouldn't know they need to rejoin.
  use GenServer, restart: :temporary
  require Logger

  @registry TpRacer.Games.RoomRegistry
  @empty_timeout_ms 60_000

  defstruct code: nil, host_id: nil, players: %{}

  # Client API
  @doc "Starts a room. Use `RoomSupervisor.open_room/2` instead"
  def start_link(opts) do
    code = Keyword.fetch!(opts, :code)
    GenServer.start_link(__MODULE__, opts, name: via(code))
  end

  @doc "Returns `true` when a room with `code` is open"
  def exists?(code), do: Registry.lookup(@registry, code) != []

  defp via(code), do: {:via, Registry, {@registry, code}}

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
  def handle_info(:close_if_empty, state) do
    if map_size(state.players) == 0 do
      Logger.info("room #{state.code} closed")
      {:stop, :normal, state}
    else
      {:noreply, state}
    end
  end
end

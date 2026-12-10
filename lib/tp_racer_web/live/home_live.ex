defmodule TpRacerWeb.HomeLive do
  @moduledoc """
  Home page: create a room or join one with an invite code.

  Creating opens a room on the server and goes to it; joining checks the
  code and goes to the room page, which does the actual join.
  """
  use TpRacerWeb, :live_view

  alias TpRacerWeb.GuestSession
  alias TpRacer.Games

  @impl true
  def mount(_params, session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Play")
     |> assign(:player, GuestSession.player(socket.assigns.current_scope, session))
     |> assign(:join_form, to_form(%{"code" => ""}, as: :join))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:play}>
      <div class="flex flex-1 flex-wrap items-center gap-16">
        <div class="flex min-w-[320px] flex-1 flex-col gap-[22px]">
          <h1 class="grad m-0 font-pixel text-[60px] leading-[1.2] tracking-[4px]">TP<br />RACER</h1>
          <.stars size={20} class="gap-3" />
          <p class="m-0 max-w-[540px] text-[32px] leading-[1.1]">
            Type each word to tear it off the roll. First to the cardboard wins.
          </p>

          <.panel class="flex max-w-[560px] flex-col gap-[18px] px-7 py-6">
            <div class="font-silk text-sm text-mute">
              PLAYER: <span id="player-name" class="text-mint">{@player.name}</span>
            </div>

            <.button id="create-room" type="button" phx-click="create_room" size="lg">
              <.arrow scale={3} /> CREATE A ROOM
            </.button>

            <.or_divider>OR JOIN A FRIEND</.or_divider>

            <.form for={@join_form} id="join-form" phx-submit="join_room" class="flex gap-3">
              <div class="min-w-0 flex-1">
                <label for={@join_form[:code].id} class="sr-only">Invite code</label>
                <input
                  type="text"
                  id={@join_form[:code].id}
                  name={@join_form[:code].name}
                  value={@join_form[:code].value}
                  placeholder="K7PQ2M"
                  maxlength="6"
                  autocomplete="off"
                  spellcheck="false"
                  required
                  class="cham box-border h-[60px] w-full border-4 border-lilac bg-night px-4 font-pixel text-[17px] tracking-[6px] text-[#FFF6E6] uppercase"
                />
              </div>
              <.button id="join-room" type="submit" variant="lilac" class="px-6">JOIN</.button>
            </.form>
          </.panel>
        </div>

        <.hanging_roll words={["ready", "set", "type"]} />
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("create_room", _params, socket) do
    # The room page joins once it's connected; the room waits a minute for it.
    case Games.create_room(socket.assigns.player) do
      {:ok, code} -> {:noreply, push_navigate(socket, to: ~p"/rooms/#{code}")}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Couldn't create a room.")}
    end
  end

  def handle_event("join_room", %{"join" => %{"code" => code}}, socket) do
    code = code |> String.trim() |> String.upcase()

    # Joining happens on the room page, from its own process. Joining here
    # would leave the room again as soon as this page navigates away.
    if Games.InviteCode.valid?(code) and Games.Room.exists?(code) do
      {:noreply, push_navigate(socket, to: ~p"/rooms/#{code}")}
    else
      {:noreply, put_flash(socket, :error, "Room not found.")}
    end
  end
end

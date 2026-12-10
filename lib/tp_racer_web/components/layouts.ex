defmodule TpRacerWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use TpRacerWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :active, :atom,
    default: nil,
    values: [nil, :play, :leaderboard, :stats, :settings, :log_in, :sign_up],
    doc: "which nav link to highlight"

  attr :main_class, :any, default: nil, doc: "extra classes for the <main> element"

  slot :inner_block, required: true

  slot :room_header,
    doc: """
    Replaces the nav bar with the big logo and these items on the right
    (room code, player count, leave). Used on the room screens.
    """

  def app(assigns) do
    ~H"""
    <div class="mx-auto flex min-h-screen w-full max-w-[1280px] flex-col gap-8 px-6 py-9 sm:px-12">
      <header :if={@room_header != []} class="flex flex-wrap items-center justify-between gap-6">
        <.logo size="lg" />
        <div class="flex flex-wrap items-center gap-3 font-silk text-lg">
          {render_slot(@room_header)}
        </div>
      </header>

      <nav
        :if={@room_header == []}
        aria-label="Main"
        class="flex flex-wrap items-center justify-between gap-4 font-silk text-lg"
      >
        <.logo />
        <ul class="m-0 flex list-none flex-wrap gap-7 p-0">
          <li><.nav_link navigate={~p"/"} active={@active == :play}>Play</.nav_link></li>
          <li>
            <.nav_link navigate={~p"/leaderboard"} active={@active == :leaderboard}>
              Leaderboard
            </.nav_link>
          </li>
          <%= if @current_scope && @current_scope.user do %>
            <li>
              <.nav_link
                navigate={~p"/stats/#{@current_scope.user.username}"}
                active={@active == :stats}
              >
                {@current_scope.user.username}
              </.nav_link>
            </li>
            <li>
              <.nav_link navigate={~p"/users/settings"} active={@active == :settings}>
                Settings
              </.nav_link>
            </li>
            <li><.nav_link href={~p"/users/log-out"} method="delete">Log out</.nav_link></li>
          <% else %>
            <li>
              <.nav_link navigate={~p"/users/log-in"} active={@active == :log_in}>Log in</.nav_link>
            </li>
            <li>
              <.nav_link navigate={~p"/users/register"} active={@active == :sign_up}>
                Sign up
              </.nav_link>
            </li>
          <% end %>
        </ul>
      </nav>

      <main class={["flex flex-1 flex-col gap-6", @main_class]}>
        {render_slot(@inner_block)}
      </main>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  attr :active, :boolean, default: false
  attr :rest, :global, include: ~w(href navigate method)
  slot :inner_block, required: true

  defp nav_link(assigns) do
    ~H"""
    <.link
      class={["no-underline", @active && "text-butter"]}
      aria-current={@active && "page"}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div
      id={@id}
      aria-live="polite"
      class="fixed top-[84px] right-4 z-50 flex flex-col items-end gap-3 sm:right-12"
    >
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end

defmodule TpRacerWeb.UserLive.ResendConfirmation do
  use TpRacerWeb, :live_view

  alias TpRacer.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.auth_shell title="RESEND CONFIRMATION EMAIL">
        <.form
          for={@form}
          id="resend_confirmation_form"
          phx-submit="send"
          class="flex flex-col gap-3.5"
        >
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />

          <.button phx-disable-with="Sending..." class="uppercase">
            <.arrow /> Send confirmation email
          </.button>
        </.form>

        <.form_footer>
          <.link navigate={~p"/users/log-in"}>Back to log in</.link>
        </.form_footer>
      </.auth_shell>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    email = Phoenix.Flash.get(socket.assigns.flash, :email)
    form = to_form(%{"email" => email}, as: "user")

    {:ok, assign(socket, form: form)}
  end

  @impl true
  def handle_event("send", %{"user" => %{"email" => email}}, socket) do
    case Accounts.resend_confirmation_instructions(email, &url(~p"/users/confirm/#{&1}")) do
      :already_confirmed ->
        {:noreply,
         socket
         |> put_flash(:info, "That account is already confirmed. You can log in.")
         |> push_navigate(to: ~p"/users/log-in")}

      :not_found ->
        {:noreply,
         socket
         |> put_flash(:error, "We couldn't find an account with that email. Create one below.")
         |> push_navigate(to: ~p"/users/register")}

      :sent ->
        {:noreply,
         socket
         |> put_flash(:info, "We sent a new confirmation link to #{email}.")
         |> push_navigate(to: ~p"/users/log-in")}
    end
  end
end

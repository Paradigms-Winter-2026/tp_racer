defmodule TpRacerWeb.UserLive.Confirmation do
  use TpRacerWeb, :live_view

  alias TpRacer.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center">
          <.header>
            Confirm your account
            <:subtitle>Click the button below to confirm your email address.</:subtitle>
          </.header>
        </div>

        <.form for={@form} id="confirmation_form" phx-submit="confirm">
          <.button phx-disable-with="Confirming..." class="btn btn-primary w-full">
            Confirm my account
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    form = to_form(%{}, as: "user")
    {:ok, assign(socket, token: token, form: form), temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("confirm", _params, socket) do
    case Accounts.confirm_user(socket.assigns.token) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Your account is confirmed. You can now log in.")
         |> push_navigate(to: ~p"/users/log-in")}

      :error ->
        {:noreply,
         socket
         |> put_flash(:error, "The confirmation link is invalid or it has expired.")
         |> push_navigate(to: ~p"/users/resend-confirmation")}
    end
  end
end

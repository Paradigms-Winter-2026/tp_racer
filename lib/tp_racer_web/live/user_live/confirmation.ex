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
            <:subtitle>Set a password to finish creating your account.</:subtitle>
          </.header>
        </div>

        <.form for={@form} id="confirmation_form" phx-submit="confirm" phx-change="validate">
          <.input
            field={@form[:password]}
            type="password"
            label="Password"
            autocomplete="new-password"
            required
            phx-mounted={JS.focus()}
          />

          <.input
            field={@form[:password_confirmation]}
            type="password"
            label="Confirm password"
            autocomplete="new-password"
            required
          />

          <.button phx-disable-with="Confirming..." class="btn btn-primary w-full">
            Set password and confirm
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    case Accounts.get_user_by_confirmation_token(token) do
      nil ->
        {:ok, invalid_link(socket)}

      user ->
        changeset = Accounts.change_user_password(user, %{}, hash_password: false)

        {:ok,
         socket
         |> assign(token: token, user: user)
         |> assign_form(changeset)}
    end
  end

  @impl true
  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset =
      Accounts.change_user_password(socket.assigns.user, user_params, hash_password: false)

    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  def handle_event("confirm", %{"user" => user_params}, socket) do
    case Accounts.confirm_user_with_password(socket.assigns.token, user_params) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Your account is confirmed. You can now log in.")
         |> push_navigate(to: ~p"/users/log-in")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, Map.put(changeset, :action, :update))}

      {:error, :invalid_token} ->
        {:noreply, invalid_link(socket)}
    end
  end

  defp invalid_link(socket) do
    socket
    |> put_flash(:error, "The confirmation link is invalid or it has expired.")
    |> push_navigate(to: ~p"/users/resend-confirmation")
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, form: to_form(changeset, as: "user"))
  end
end

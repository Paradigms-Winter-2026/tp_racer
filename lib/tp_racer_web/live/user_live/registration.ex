defmodule TpRacerWeb.UserLive.Registration do
  use TpRacerWeb, :live_view

  alias TpRacer.Accounts
  alias TpRacer.Accounts.User

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:sign_up}>
      <.auth_shell title="SIGN UP">
        <.form
          for={@form}
          id="registration_form"
          phx-submit="save"
          phx-change="validate"
          class="flex flex-col gap-3.5"
        >
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="email"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />

          <.input
            field={@form[:username]}
            type="text"
            label="Username · 3–20 chars"
            autocomplete="username"
            spellcheck="false"
            minlength="3"
            maxlength="20"
            required
          />

          <p class="m-0 text-[22px] leading-tight text-mute">
            We’ll email you a link to set your password.
          </p>

          <.button phx-disable-with="Sending link..." class="uppercase">
            <.arrow /> Email me a setup link
          </.button>
        </.form>

        <.or_divider>OR SIGN UP WITH</.or_divider>
        <div class="flex gap-3">
          <.button href={~p"/auth/github"} variant="lilac" class="flex-1 text-xs">GITHUB</.button>
          <.button href={~p"/auth/google"} variant="blush" class="flex-1 text-xs">GOOGLE</.button>
        </div>

        <.form_footer>
          <span>Already registered? <.link navigate={~p"/users/log-in"}>Log in</.link></span>
        </.form_footer>
      </.auth_shell>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: TpRacerWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    changeset = Accounts.change_user_registration(%User{}, %{}, validate_unique: false)

    {:ok, socket |> assign(:page_title, "Sign up") |> assign_form(changeset),
     temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("save", %{"user" => user_params}, socket) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        {:ok, _} =
          Accounts.deliver_user_confirmation_instructions(
            user,
            &url(~p"/users/confirm/#{&1}")
          )

        {:noreply,
         socket
         |> put_flash(:info, "Check #{user.email} for a link to set your password.")
         |> push_navigate(to: ~p"/users/log-in")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = Accounts.change_user_registration(%User{}, user_params, validate_unique: false)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end

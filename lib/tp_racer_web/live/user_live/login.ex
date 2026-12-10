defmodule TpRacerWeb.UserLive.Login do
  use TpRacerWeb, :live_view

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:log_in}>
      <.auth_shell title="LOG IN">
        <:subtitle :if={@current_scope}>
          You need to reauthenticate to perform sensitive actions on your account.
        </:subtitle>

        <div :if={local_mail_adapter?()} class="cham-s bg-night px-4 py-3 text-xl leading-tight">
          You are running the local mail adapter. To see sent emails, visit <.link href="/dev/mailbox">the mailbox page</.link>.
        </div>

        <.form
          :let={f}
          for={@form}
          id="login_form_password"
          action={~p"/users/log-in"}
          phx-submit="submit_password"
          phx-trigger-action={@trigger_submit}
          class="flex flex-col gap-3.5"
        >
          <.input
            readonly={!!@current_scope}
            field={f[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            spellcheck="false"
            required
          />
          <.input
            field={@form[:password]}
            type="password"
            label="Password"
            autocomplete="current-password"
            spellcheck="false"
          />
          <.button name={@form[:remember_me].name} value="true" class="uppercase">
            <.arrow /> Log in and stay logged in
          </.button>
          <.button variant="secondary" class="text-xs uppercase">
            Log in only this time
          </.button>
        </.form>

        <.or_divider>OR CONTINUE WITH</.or_divider>
        <div class="flex gap-3">
          <.button href={~p"/auth/github"} variant="lilac" class="flex-1 text-xs">GITHUB</.button>
          <.button href={~p"/auth/google"} variant="blush" class="flex-1 text-xs">GOOGLE</.button>
        </div>

        <.form_footer :if={!@current_scope}>
          <span>
            Don't have an account? <.link navigate={~p"/users/register"}>Sign up</.link>
          </span>
          <span>
            Didn't get a confirmation email?
            <.link navigate={~p"/users/resend-confirmation"} class="text-mute">Resend it</.link>
          </span>
        </.form_footer>
      </.auth_shell>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    email =
      Phoenix.Flash.get(socket.assigns.flash, :email) ||
        get_in(socket.assigns, [:current_scope, Access.key(:user), Access.key(:email)])

    form = to_form(%{"email" => email}, as: "user")

    {:ok, assign(socket, form: form, trigger_submit: false, page_title: "Log in")}
  end

  @impl true
  def handle_event("submit_password", _params, socket) do
    {:noreply, assign(socket, :trigger_submit, true)}
  end

  defp local_mail_adapter? do
    Application.get_env(:tp_racer, TpRacer.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end

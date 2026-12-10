defmodule TpRacerWeb.AuthController do
  use TpRacerWeb, :controller
  plug Ueberauth

  alias TpRacer.Accounts
  alias TpRacerWeb.UserAuth

  def request(conn, _params), do: conn

  # Already logged in: re-authenticate with an account that's already linked,
  # or link a new one. This clause must come first so it matches before the
  # sign-in one.
  def callback(
        %{assigns: %{ueberauth_auth: auth, current_scope: %{user: %{} = user}}} = conn,
        _params
      ) do
    user_id = user.id

    case Accounts.get_user_identity(auth.provider, auth.uid) do
      # Own identity: re-authenticate. The reloaded user has no
      # authenticated_at, so the new token gets the current time.
      %{user_id: ^user_id} ->
        conn
        |> put_flash(:info, "Re-authenticated.")
        |> UserAuth.log_in_user(Accounts.get_user!(user_id))

      # Linking adds a way to log in, so it needs a recent login, like the
      # rest of Settings.
      nil ->
        if Accounts.sudo_mode?(user) do
          link_account(conn, user, auth)
        else
          conn
          |> put_flash(:error, "Log in again before linking an account.")
          |> redirect(to: ~p"/users/log-in")
        end

      _other_users_identity ->
        conn
        |> put_flash(:error, "That account is already linked to another user.")
        |> redirect(to: ~p"/users/settings")
    end
  end

  # Not logged in: normal OAuth sign-in
  def callback(%{assigns: %{ueberauth_auth: auth}} = conn, _params) do
    with {:ok, email} <- verified_email(auth),
         {:ok, user} <-
           Accounts.find_or_create_oauth_user(%{
             provider: auth.provider,
             uid: auth.uid,
             email: email,
             nickname: auth.info.nickname
           }) do
      conn
      |> put_flash(:info, "Welcome!")
      |> UserAuth.log_in_user(user)
    else
      {:error, :unverified_email} ->
        conn
        |> put_flash(:error, "Your #{auth.provider} email isn't verified.")
        |> redirect(to: ~p"/users/register")

      {:error, _} ->
        conn
        |> put_flash(:error, "Could not sign in with #{auth.provider}.")
        |> redirect(to: ~p"/users/register")
    end
  end

  def callback(%{assigns: %{ueberauth_failure: _}} = conn, _params) do
    conn
    |> put_flash(:error, "Authentication failed.")
    |> redirect(to: ~p"/users/register")
  end

  defp link_account(conn, user, auth) do
    case Accounts.link_identity(user, auth) do
      {:ok, _identity} ->
        put_flash(conn, :info, "Account linked.")

      {:error, _changeset} ->
        put_flash(conn, :error, "Could not link that account.")
    end
    |> redirect(to: ~p"/users/settings")
  end

  # for google we just check `email_verified` that they give us
  defp verified_email(%{provider: :google, info: %{email: email}, extra: %{raw_info: %{user: u}}}) do
    if u["email_verified"] == true, do: {:ok, email}, else: {:error, :unverified_email}
  end

  # github accounts can have multiple emails which can be unverified so to
  # verify we search for emails that are both flagged as primary and verified
  defp verified_email(%{provider: :github, extra: %{raw_info: %{user: u}}}) do
    case Enum.find(u["emails"] || [], &(&1["primary"] && &1["verified"])) do
      %{"email" => email} -> {:ok, email}
      nil -> {:error, :unverified_email}
    end
  end

  # Anything else (other provider, weird payload)
  defp verified_email(_auth), do: {:error, :unverified_email}
end

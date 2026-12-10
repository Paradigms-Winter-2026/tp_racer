defmodule TpRacerWeb.AuthControllerTest do
  use TpRacerWeb.ConnCase, async: true

  import TpRacer.AccountsFixtures

  alias TpRacer.Accounts
  alias TpRacer.Accounts.UserIdentity
  alias TpRacer.Repo

  describe "callback while logged in" do
    test "links a new account when the login is recent", %{conn: conn} do
      user = user_fixture()

      conn =
        conn
        |> log_in_user(user)
        |> oauth_callback(github_auth("gh-new"))

      assert redirected_to(conn) == ~p"/users/settings"
      assert Repo.get_by!(UserIdentity, provider_uid: "gh-new").user_id == user.id
    end

    test "won't link a new account when the login is old", %{conn: conn} do
      user = user_fixture()

      conn =
        conn
        |> log_in_user(user, token_authenticated_at: minutes_ago(30))
        |> oauth_callback(github_auth("gh-new"))

      assert redirected_to(conn) == ~p"/users/log-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Log in again"
      refute Repo.get_by(UserIdentity, user_id: user.id)
    end

    test "an account that's already linked logs the user in again", %{conn: conn} do
      user = user_fixture()
      {:ok, _} = Accounts.link_identity(user, github_auth("gh-mine"))

      conn =
        conn
        |> log_in_user(user, token_authenticated_at: minutes_ago(30))
        |> oauth_callback(github_auth("gh-mine"))

      {session_user, _} = Accounts.get_user_by_session_token(get_session(conn, :user_token))
      assert session_user.id == user.id
      assert Accounts.sudo_mode?(session_user)
    end

    test "refuses an account linked to another user", %{conn: conn} do
      other = user_fixture()
      {:ok, _} = Accounts.link_identity(other, github_auth("gh-other"))

      conn =
        conn
        |> log_in_user(user_fixture())
        |> oauth_callback(github_auth("gh-other"))

      assert redirected_to(conn) == ~p"/users/settings"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "already linked"
      assert Repo.get_by!(UserIdentity, provider_uid: "gh-other").user_id == other.id
    end
  end

  # Ueberauth's plug would try to exchange the callback code with GitHub, so
  # run the browser pipeline and call the action with the auth struct
  # Ueberauth would have assigned.
  defp oauth_callback(conn, %Ueberauth.Auth{} = auth) do
    conn
    |> bypass_through(TpRacerWeb.Router, [:browser])
    |> get(~p"/auth/github/callback")
    |> assign(:ueberauth_auth, auth)
    |> TpRacerWeb.AuthController.callback(%{})
  end

  defp github_auth(uid) do
    email = "#{uid}@example.com"

    %Ueberauth.Auth{
      provider: :github,
      uid: uid,
      info: %Ueberauth.Auth.Info{email: email},
      extra: %Ueberauth.Auth.Extra{
        raw_info: %{
          user: %{"emails" => [%{"email" => email, "primary" => true, "verified" => true}]}
        }
      }
    }
  end

  defp minutes_ago(n), do: DateTime.add(DateTime.utc_now(:second), -n, :minute)
end

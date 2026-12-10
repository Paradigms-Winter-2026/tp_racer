defmodule TpRacer.Accounts do
  @moduledoc """
  The Accounts context.
  """

  import Ecto.Query, warn: false
  alias TpRacer.Repo

  alias TpRacer.Accounts.{User, UserIdentity, UserToken, UserNotifier}

  ## Database getters

  @doc """
  Gets a user by email.

  ## Examples

      iex> get_user_by_email("foo@example.com")
      %User{}

      iex> get_user_by_email("unknown@example.com")
      nil

  """
  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  @doc """
  Gets a user by username, ignoring case.

  Raises `Ecto.NoResultsError` if there is no such user.
  """
  def get_user_by_username!(username) when is_binary(username) do
    Repo.get_by!(User, username: username)
  end

  @doc """
  Gets a user by email and password.

  ## Examples

      iex> get_user_by_email_and_password("foo@example.com", "correct_password")
      %User{}

      iex> get_user_by_email_and_password("foo@example.com", "invalid_password")
      nil

  """
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = Repo.get_by(User, email: email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.

  ## Examples

      iex> get_user!(123)
      %User{}

      iex> get_user!(456)
      ** (Ecto.NoResultsError)

  """
  def get_user!(id), do: Repo.get!(User, id)

  ## User registration

  @doc """
  Registers an unconfirmed user with an email and username.

  If the email belongs to an unconfirmed account, that account is returned
  so the setup link can be sent again. Send the link with
  `deliver_user_confirmation_instructions/2`.
  """
  def register_user(attrs) do
    email = attrs[:email] || attrs["email"]

    case is_binary(email) && get_user_by_email(email) do
      %User{confirmed_at: nil} = user ->
        {:ok, user}

      _ ->
        %User{}
        |> User.registration_changeset(attrs)
        |> Repo.insert()
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking user registration changes.

  See `TpRacer.Accounts.User.registration_changeset/3` for supported options.

  ## Examples

      iex> change_user_registration(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_registration(user, attrs \\ %{}, opts \\ []) do
    User.registration_changeset(user, attrs, opts)
  end

  ## Settings

  @doc """
  Checks whether the user is in sudo mode.

  The user is in sudo mode when the last authentication was done no further
  than 20 minutes ago. The limit can be given as second argument in minutes.
  """
  def sudo_mode?(user, minutes \\ -20)

  def sudo_mode?(%User{authenticated_at: ts}, minutes) when is_struct(ts, DateTime) do
    DateTime.after?(ts, DateTime.utc_now() |> DateTime.add(minutes, :minute))
  end

  def sudo_mode?(_user, _minutes), do: false

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user email.

  See `TpRacer.Accounts.User.email_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_email(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_email(user, attrs \\ %{}, opts \\ []) do
    User.email_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user email using the given token.

  If the token matches, the user email is updated and the token is deleted.
  """
  def update_user_email(user, token) do
    context = "change:#{user.email}"

    Repo.transact(fn ->
      with {:ok, query} <- UserToken.verify_change_email_token_query(token, context),
           %UserToken{sent_to: email} <- Repo.one(query),
           {:ok, user} <- Repo.update(User.email_changeset(user, %{email: email})),
           {_count, _result} <-
             Repo.delete_all(from(UserToken, where: [user_id: ^user.id, context: ^context])) do
        {:ok, user}
      else
        _ -> {:error, :transaction_aborted}
      end
    end)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user password.

  See `TpRacer.Accounts.User.password_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_password(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_password(user, attrs \\ %{}, opts \\ []) do
    User.password_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user password.

  Returns a tuple with the updated user, as well as a list of expired tokens.

  ## Examples

      iex> update_user_password(user, %{password: ...})
      {:ok, {%User{}, [...]}}

      iex> update_user_password(user, %{password: "too short"})
      {:error, %Ecto.Changeset{}}

  """
  def update_user_password(user, attrs) do
    user
    |> User.password_changeset(attrs)
    |> update_user_and_delete_all_tokens()
  end

  ## Session

  @doc """
  Generates a session token.
  """
  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    Repo.insert!(user_token)
    token
  end

  @doc """
  Gets the user with the given signed token.

  If the token is valid `{user, token_inserted_at}` is returned, otherwise `nil` is returned.
  """
  def get_user_by_session_token(token) do
    {:ok, query} = UserToken.verify_session_token_query(token)
    Repo.one(query)
  end

  @doc """
  Deletes the signed token with the given context.
  """
  def delete_user_session_token(token) do
    Repo.delete_all(from(UserToken, where: [token: ^token, context: "session"]))
    :ok
  end

  ## Email confirmation

  @doc ~S"""
  Delivers the email confirmation instructions to the given user.

  Any previous confirmation tokens for the user are removed first, so only the
  most recent link works. Returns `{:error, :already_confirmed}` if the user
  is already confirmed.

  ## Examples

      iex> deliver_user_confirmation_instructions(user, &url(~p"/users/confirm/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  def deliver_user_confirmation_instructions(%User{confirmed_at: nil} = user, confirm_url_fun)
      when is_function(confirm_url_fun, 1) do
    Repo.delete_all(from(t in UserToken, where: t.user_id == ^user.id and t.context == "confirm"))

    {encoded_token, user_token} = UserToken.build_email_token(user, "confirm")
    Repo.insert!(user_token)
    UserNotifier.deliver_confirmation_instructions(user, confirm_url_fun.(encoded_token))
  end

  def deliver_user_confirmation_instructions(%User{}, _confirm_url_fun),
    do: {:error, :already_confirmed}

  @doc """
  Resends the confirmation email if the account exists and is unconfirmed.

  Returns `:sent` if a new email was sent, `:already_confirmed` if the
  account is confirmed, and `:not_found` if no account has that email.
  """
  def resend_confirmation_instructions(email, confirm_url_fun)
      when is_binary(email) and is_function(confirm_url_fun, 1) do
    case get_user_by_email(email) do
      %User{confirmed_at: nil} = user ->
        deliver_user_confirmation_instructions(user, confirm_url_fun)
        :sent

      %User{} ->
        :already_confirmed

      nil ->
        :not_found
    end
  end

  @doc """
  Returns the unconfirmed user for a valid confirmation token, or `nil`.
  """
  def get_user_by_confirmation_token(token) do
    with {:ok, query} <- UserToken.verify_confirm_token_query(token),
         {%User{confirmed_at: nil} = user, _token} <- Repo.one(query) do
      user
    else
      _ -> nil
    end
  end

  @doc """
  Sets the password and confirms the account in one update.

  This does not log the user in. All of the user's tokens are deleted, so the
  link only works once. Returns `{:ok, user}`, `{:error, changeset}` for an
  invalid password, or `{:error, :invalid_token}`.
  """
  def confirm_user_with_password(token, attrs) do
    case get_user_by_confirmation_token(token) do
      nil ->
        {:error, :invalid_token}

      user ->
        changeset =
          user
          |> User.password_changeset(attrs)
          |> User.confirm_changeset()

        with {:ok, {user, _expired}} <- update_user_and_delete_all_tokens(changeset) do
          {:ok, user}
        end
    end
  end

  ## Email change

  @doc ~S"""
  Delivers the update email instructions to the given user.

  ## Examples

      iex> deliver_user_update_email_instructions(user, current_email, &url(~p"/users/settings/confirm-email/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  def deliver_user_update_email_instructions(%User{} = user, current_email, update_email_url_fun)
      when is_function(update_email_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "change:#{current_email}")

    Repo.insert!(user_token)
    UserNotifier.deliver_update_email_instructions(user, update_email_url_fun.(encoded_token))
  end

  ## OAuth

  @doc """
  Finds a user by email or creates a confirmed one from OAuth provider data.

  Only pass emails the provider has verified. Returns `{:error, :no_email}`
  if the provider gave none.

  A new user's username comes from the optional `:nickname` (e.g. the GitHub
  login), or else the part of the email before the `@`.
  """
  def find_or_create_oauth_user(%{provider: provider, uid: uid, email: email} = attrs)
      when not is_nil(provider) and not is_nil(uid) and is_binary(email) do
    provider = to_string(provider)
    uid = to_string(uid)

    case get_identity(provider, uid) do
      %UserIdentity{user_id: user_id} -> {:ok, get_user!(user_id)}
      nil -> create_identity_for_email(provider, uid, email, attrs[:nickname])
    end
  end

  def find_or_create_oauth_user(_), do: {:error, :no_email}

  @doc """
  Links an OAuth identity from Ueberauth to an existing user.

  If the user has no identity for the provider, a new row is inserted. If they
  already have one, it is updated in place with the new `provider_uid` and
  `provider_email`, so a user can switch to a different GitHub or Google
  account. This relies on the unique index on `[:user_id, :provider]`.
  """
  def link_identity(user, %Ueberauth.Auth{} = auth) do
    %UserIdentity{user_id: user.id}
    |> UserIdentity.changeset(%{
      provider: to_string(auth.provider),
      provider_uid: to_string(auth.uid),
      provider_email: auth.info.email
    })
    |> Repo.insert(
      on_conflict: {:replace, [:provider_uid, :provider_email, :updated_at]},
      conflict_target: [:user_id, :provider]
    )
  end

  @doc """
  Returns the names of the OAuth providers linked to the given user.

  Each entry is the provider string stored on the identity, such as
  `"github"` or `"google"`. Returns an empty list if the user has no linked
  identities.
  """
  def list_linked_providers(user) do
    Repo.all(from i in UserIdentity, where: i.user_id == ^user.id, select: i.provider)
  end

  @doc """
  Returns the identity for a provider account, or `nil`.
  """
  def get_user_identity(provider, uid) do
    get_identity(to_string(provider), to_string(uid))
  end

  defp get_identity(provider, uid) do
    Repo.get_by(UserIdentity, provider: provider, provider_uid: uid)
  end

  defp create_identity_for_email(provider, uid, email, nickname) do
    Repo.transact(fn ->
      with {:ok, user} <- get_or_create_confirmed_user(email, nickname),
           {:ok, _identity} <- insert_identity(user, provider, uid, email) do
        {:ok, user}
      end
    end)
  end

  defp get_or_create_confirmed_user(email, nickname) do
    case get_user_by_email(email) do
      %User{confirmed_at: nil} = user ->
        confirm_oauth_user(user)

      %User{} = user ->
        {:ok, user}

      nil ->
        username = available_username(nickname || email)

        %User{}
        |> User.registration_changeset(%{email: email, username: username})
        |> Ecto.Changeset.put_change(:confirmed_at, DateTime.utc_now(:second))
        |> Repo.insert()
    end
  end

  # An unconfirmed account may carry a password set by someone other than the
  # owner of the email. The provider has now verified the email, so confirm
  # the account and discard any password. Tokens are deleted too, which also
  # invalidates any pending confirmation link.
  defp confirm_oauth_user(user) do
    user
    |> User.confirm_changeset()
    |> Ecto.Changeset.put_change(:hashed_password, nil)
    |> update_user_and_delete_all_tokens()
    |> case do
      {:ok, {user, _expired}} -> {:ok, user}
      {:error, _} = error -> error
    end
  end

  # Turns a GitHub login or an email into a username that passes
  # `User.registration_changeset/3` and isn't taken yet:
  # "jane.doe@example.com" -> "jane_doe", then "jane_doe_4821" if that exists.
  defp available_username(source) do
    base =
      source
      |> String.split("@")
      |> hd()
      |> String.replace(~r/[^a-zA-Z0-9_]/, "_")
      |> String.slice(0, 20)
      |> String.pad_trailing(3, "_")

    if username_taken?(base), do: username_with_suffix(base), else: base
  end

  defp username_with_suffix(base) do
    suffix = "_#{:rand.uniform(9999)}"
    candidate = String.slice(base, 0, 20 - String.length(suffix)) <> suffix

    if username_taken?(candidate), do: username_with_suffix(base), else: candidate
  end

  # username is citext, so this check ignores case like the unique index does
  defp username_taken?(username) do
    Repo.exists?(from u in User, where: u.username == ^username)
  end

  defp insert_identity(user, provider, uid, email) do
    user
    |> Ecto.build_assoc(:identities)
    |> UserIdentity.changeset(%{
      provider: provider,
      provider_uid: uid,
      provider_email: email
    })
    |> Repo.insert()
  end

  ## Token helper

  defp update_user_and_delete_all_tokens(changeset) do
    Repo.transact(fn ->
      with {:ok, user} <- Repo.update(changeset) do
        tokens_to_expire = Repo.all_by(UserToken, user_id: user.id)

        Repo.delete_all(from(t in UserToken, where: t.id in ^Enum.map(tokens_to_expire, & &1.id)))

        {:ok, {user, tokens_to_expire}}
      end
    end)
  end
end

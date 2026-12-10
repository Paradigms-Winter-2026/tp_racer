defmodule TpRacer.Accounts.UserIdentity do
  use Ecto.Schema
  import Ecto.Changeset

  schema "user_identities" do
    field :provider, :string
    field :provider_uid, :string
    field :provider_email, :string
    belongs_to :user, TpRacer.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def changeset(identity, attrs) do
    identity
    |> cast(attrs, [:provider, :provider_uid, :provider_email])
    |> validate_required([:provider, :provider_uid])
    |> unique_constraint([:provider, :provider_uid],
      message: "is already linked to another account"
    )
    |> unique_constraint([:user_id, :provider],
      message: "already has an account linked for this provider"
    )
  end
end

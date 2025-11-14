defmodule Przma.Auth.User do
  @moduledoc """
  User schema and functions with extended fields including OTP support.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query
  alias Przma.Repo

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "users" do
    field :first_name, :string
    field :last_name, :string
    field :username, :string
    field :email, :string
    field :password, :string, virtual: true
    field :password_confirmation, :string, virtual: true
    field :password_hash, :string
    field :tenant_id, :binary_id
    field :status, Ecto.Enum, values: [:active, :inactive, :suspended], default: :active

    # Additional fields
    field :deleted_at, :utc_datetime
    field :is_active, :boolean, default: true
    field :is_verified, :boolean, default: false
    field :auth_provider, :string, default: "local"
    field :failed_login_attempts, :integer, default: 0
    field :last_login_at, :utc_datetime
    field :password_changed_at, :utc_datetime
    field :mfa_enabled, :boolean, default: false
    field :mfa_secret, :string

    # OTP fields
    field :otp_code, :string
    field :otp_expires_at, :utc_datetime
    field :otp_used, :boolean, default: false

    many_to_many :roles, Przma.Auth.Role, join_through: "user_roles"
    has_many :sessions, Przma.Auth.Session

    timestamps(type: :utc_datetime, inserted_at: :created_at, updated_at: :updated_at)
  end

  @doc """
  Registration changeset for new user creation.
  """
  def registration_changeset(user, attrs) do
    user
    |> cast(attrs, [
      :first_name,
      :last_name,
      :username,
      :email,
      :password,
      :password_confirmation,
      :tenant_id,
      :auth_provider
    ])
    |> validate_required([:first_name, :last_name, :email, :password, :password_confirmation])
    |> validate_format(:email, ~r/^[^\s]+@[^\s]+\.[^\s]+$/)
    |> validate_length(:password, min: 8)
    |> validate_password_confirmation()
    |> validate_password_strength()
    |> unique_constraint(:username)
    |> unique_constraint(:email)
    |> put_default_values()
    |> hash_password()
  end

  @doc """
  Standard changeset for user creation and updates.
  """
  def changeset(user, attrs) do
    user
    |> cast(attrs, [
      :first_name,
      :last_name,
      :username,
      :email,
      :password,
      :password_confirmation,
      :is_verified,
      :is_active,
      :tenant_id
    ])
    |> validate_required([:email, :password])
    |> validate_format(:email, ~r/^[^\s]+@[^\s]+\.[^\s]+$/, message: "must be a valid email")
    |> validate_length(:password, min: 8)
    |> validate_password_strength()
    |> validate_password_confirmation()
    |> unique_constraint(:username)
    |> unique_constraint(:email)
    |> put_default_values()
    |> hash_password()
  end

  @doc """
  Changeset for updating OTP information.
  """
  def otp_changeset(user, attrs) do
    user
    |> cast(attrs, [:otp_code, :otp_expires_at, :otp_used])
    |> validate_required([:otp_code, :otp_expires_at])
  end

  @doc """
  Changeset for marking OTP as used.
  """
  def mark_otp_used_changeset(user) do
    change(user, otp_used: true)
  end

  @doc """
  Changeset for verifying user account.
  """
  def verify_user_changeset(user) do
    change(user, is_verified: true)
  end

  # Default values
  defp put_default_values(changeset) do
    changeset
    |> put_change(:is_active, true)
    |> put_change(:is_verified, false)
    |> put_change(:auth_provider, get_field(changeset, :auth_provider) || "local")
    |> put_change(:failed_login_attempts, 0)
  end

  # Email-based queries
  def get(user_id) do
    case Repo.get(__MODULE__, user_id) do
      nil -> {:error, :not_found}
      user -> {:ok, user}
    end
  end

  def get_by_username(username) do
    case Repo.get_by(__MODULE__, username: username) do
      nil -> {:error, :not_found}
      user -> {:ok, user}
    end
  end

  def get_by_email(email) do
    case Repo.get_by(__MODULE__, email: email) do
      nil -> {:error, :not_found}
      user -> {:ok, user}
    end
  end

  # Verify password
  def verify_password(user, password) do
    Pbkdf2.verify_pass(password, user.password_hash)
  end

  # Update password logic
  def update_password(user, new_password) do
    user
    |> change()
    |> put_change(:password, new_password)
    |> validate_length(:password, min: 8)
    |> validate_password_strength()
    |> hash_password()
    |> Repo.update()
  end

  # Hash password using Pbkdf2
  defp hash_password(changeset) do
    case get_change(changeset, :password) do
      nil -> changeset
      password ->
        changeset
        |> put_change(:password_hash, Pbkdf2.hash_pwd_salt(password))
        |> delete_change(:password)
        |> delete_change(:password_confirmation)
    end
  end

  # Password confirmation check
  defp validate_password_confirmation(changeset) do
    validate_confirmation(changeset, :password, message: "does not match password")
  end

  # Password strength rules
  defp validate_password_strength(changeset) do
    password = get_change(changeset, :password)

    if password do
      cond do
        String.length(password) < 8 ->
          add_error(changeset, :password, "must be at least 8 characters")

        not String.match?(password, ~r/[a-z]/) ->
          add_error(changeset, :password, "must contain lowercase letter")

        not String.match?(password, ~r/[A-Z]/) ->
          add_error(changeset, :password, "must contain uppercase letter")

        not String.match?(password, ~r/[0-9]/) ->
          add_error(changeset, :password, "must contain number")

        true ->
          changeset
      end
    else
      changeset
    end
  end
end

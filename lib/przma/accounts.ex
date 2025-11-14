defmodule Przma.Accounts do
  @moduledoc """
  The Accounts context for managing users, members, and organizations.
  """

  import Ecto.Query, warn: false
  alias Przma.Repo
  alias Przma.Schemas.{Organization, Member}
  alias Przma.Auth.{User, Role}

  # ============================================================================
  # ORGANIZATIONS
  # ============================================================================

  @doc """
  Creates an organization.
  """
  def create_organization(attrs \\ %{}) do
    %Organization{}
    |> Organization.changeset(attrs)
    |> Repo.insert()
  end

  @spec get_organization(any()) :: {:error, :not_found} | {:ok, any()}
  @doc """
  Gets an organization by ID.
  """
  def get_organization(id) do
    case Repo.get(Organization, id) do
      nil -> {:error, :not_found}
      org -> {:ok, org}
    end
  end

  @doc """
  Gets an organization by slug.
  """
  def get_organization_by_slug(slug) do
    case Repo.get_by(Organization, slug: slug) do
      nil -> {:error, :not_found}
      org -> {:ok, org}
    end
  end

  @doc """
  Updates an organization.
  """
  def update_organization(%Organization{} = organization, attrs) do
    organization
    |> Organization.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes an organization (soft delete by changing status).
  """
  def delete_organization(%Organization{} = organization) do
    update_organization(organization, %{status: :cancelled})
  end

  # ============================================================================
  # MEMBERS
  # ============================================================================

  @doc """
  Lists all members for an organization.
  """
  def list_members(organization_id, filters \\ %{}) do
    query = from m in Member,
      where: m.organization_id == ^organization_id,
      order_by: [desc: m.inserted_at]

    query
    |> apply_member_filters(filters)
    |> limit(^Map.get(filters, :limit, 100))
    |> Repo.all()
  end

  @doc """
  Gets a member by ID within an organization.
  """
  def get_member(id, organization_id) do
    case Repo.get_by(Member, id: id, organization_id: organization_id) do
      nil -> {:error, :not_found}
      member -> {:ok, member}
    end
  end

  @doc """
  Gets a member by email within an organization.
  """
  def get_member_by_email(email, organization_id) do
    case Repo.get_by(Member, email: email, organization_id: organization_id) do
      nil -> {:error, :not_found}
      member -> {:ok, member}
    end
  end

  @doc """
  Creates a member.
  """
  def create_member(attrs \\ %{}) do
    %Member{}
    |> Member.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a member.
  """
  def update_member(%Member{} = member, attrs) do
    member
    |> Member.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a member (soft delete).
  """
  def delete_member(%Member{} = member) do
    update_member(member, %{status: :inactive})
  end

  @doc """
  Updates member roles.
  """
  def update_member_roles(%Member{} = member, role_names) when is_list(role_names) do
    roles = from(r in Role, where: r.name in ^role_names)
    |> Repo.all()

    member
    |> Repo.preload(:roles)
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.put_assoc(:roles, roles)
    |> Repo.update()
  end

  @doc """
  Invites a new member to an organization.
  """
  def invite_member(organization_id, email, role) do
    case get_member_by_email(email, organization_id) do
      {:ok, _member} ->
        {:error, :already_member}

      {:error, :not_found} ->
        token = generate_invitation_token()

        invitation = %{
          id: Ecto.UUID.generate(),
          organization_id: organization_id,
          email: email,
          role: role,
          token: token,
          expires_at: DateTime.utc_now() |> DateTime.add(7 * 24 * 3600, :second)
        }

        {:ok, invitation}
    end
  end

  @doc """
  Gets activity summary for a member.
  """
  def get_activity_summary(member_id, organization_id) do
    activity_counts = from(a in Przma.Schemas.Activity,
      where: a.actor_id == ^member_id and a.organization_id == ^organization_id,
      group_by: a.verb,
      select: {a.verb, count(a.id)}
    )
    |> Repo.all()
    |> Enum.into(%{})

    recent_activities = from(a in Przma.Schemas.Activity,
      where: a.actor_id == ^member_id and a.organization_id == ^organization_id,
      order_by: [desc: a.published],
      limit: 10
    )
    |> Repo.all()

    preserve_coverage = from(a in Przma.Schemas.Activity,
      where: a.actor_id == ^member_id and a.organization_id == ^organization_id,
      select: fragment("ARRAY_AGG(DISTINCT unnest(?))", a.preserve)
    )
    |> Repo.one()
    |> case do
      nil -> []
      preserve -> preserve |> Enum.uniq()
    end

    seven_p_coverage = from(a in Przma.Schemas.Activity,
      where: a.actor_id == ^member_id and a.organization_id == ^organization_id,
      select: fragment("ARRAY_AGG(DISTINCT unnest(?))", a.seven_p)
    )
    |> Repo.one()
    |> case do
      nil -> []
      seven_p -> seven_p |> Enum.uniq()
    end

    %{
      total_activities: Enum.sum(Map.values(activity_counts)),
      activity_counts: activity_counts,
      recent_activities: recent_activities,
      preserve_coverage: preserve_coverage,
      seven_p_coverage: seven_p_coverage
    }
  end

  # ============================================================================
  # USERS (Auth)
  # ============================================================================

  @doc """
  Creates a user with OTP verification required.
  """
  def create_user(attrs \\ %{}) do
    # Users start unverified
    attrs = Map.put(attrs, "is_verified", false)

    %User{}
    |> User.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Gets a user by ID.
  """
  def get_user(id) do
    case Repo.get(User, id) do
      nil -> {:error, :not_found}
      user -> {:ok, user}
    end
  end

  @doc """
  Gets a user by username.
  """
  def get_user_by_username(username) do
    case Repo.get_by(User, username: username) do
      nil -> {:error, :not_found}
      user -> {:ok, Repo.preload(user, :roles)}
    end
  end

  @doc """
  Gets a user by email.
  """
  def get_user_by_email(email) do
    case Repo.get_by(User, email: email) do
      nil -> {:error, :not_found}
      user -> {:ok, Repo.preload(user, :roles)}
    end
  end

  @doc """
  Authenticates a user by username and password.
  """
  def authenticate_user(username, password) do
    case Repo.get_by(User, username: username) do
      nil ->
        Pbkdf2.no_user_verify()
        {:error, :user_not_found}

      user ->
        if Pbkdf2.verify_pass(password, user.password_hash) do
          # Check if user is verified
          if user.is_verified do
            {:ok, user}
          else
            {:error, :email_not_verified}
          end
        else
          {:error, :invalid_password}
        end
    end
  end

  # ============================================================================
  # OTP FUNCTIONS
  # ============================================================================

  @doc """
  Updates user with OTP code and expiry.
  """
  def update_user_otp(%User{} = user, code, expires_at) do
    attrs = %{
      otp_code: code,
      otp_expires_at: expires_at,
      otp_used: false
    }

    user
    |> User.otp_changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Generates and updates user with new OTP.
  """
  def generate_and_update_otp(%User{} = user) do
    code = :rand.uniform(899_999) + 100_000 |> Integer.to_string()
    now = DateTime.truncate(DateTime.utc_now(), :second)
    otp_expires_at = DateTime.add(now, 300) # 5 minutes

    update_user_otp(user, code, otp_expires_at)
  end

  @doc """
  Verifies OTP for a user.
  """
  def verify_otp(user_id, otp_code) do
    now = DateTime.utc_now()

    case Repo.get(User, user_id) do
      nil ->
        {:error, "User not found"}

      %User{otp_used: true} ->
        {:error, "OTP already used"}

      %User{otp_code: nil} ->
        {:error, "No OTP generated"}

      %User{otp_expires_at: nil} ->
        {:error, "Invalid OTP"}

      %User{otp_code: stored_code, otp_expires_at: otp_expires_at} = user ->
        if stored_code == otp_code do
          if DateTime.compare(otp_expires_at, now) == :gt do
            {:ok, user}
          else
            {:error, "OTP has expired"}
          end
        else
          {:error, "Invalid OTP code"}
        end
    end
  end

  @doc """
  Marks OTP as used for a user.
  """
  def mark_otp_used(%User{} = user) do
    user
    |> User.mark_otp_used_changeset()
    |> Repo.update()
  end

  @doc """
  Verifies user account (sets is_verified to true).
  """
  def verify_user(%User{} = user) do
    user
    |> User.verify_user_changeset()
    |> Repo.update()
  end

  def verify_user(user_id) when is_binary(user_id) do
    case get_user(user_id) do
      {:ok, user} -> verify_user(user)
      error -> error
    end
  end

  @doc """
  Sends OTP email to user.
  """
  def send_otp_email(%User{} = user, otp_code) do
    otp_url = "http://localhost:4000/otp_verify/#{user.id}"

    email =
      Swoosh.Email.new()
      |> Swoosh.Email.from({"Przma", "no-reply@przma.com"})
      |> Swoosh.Email.to(user.email)
      |> Swoosh.Email.subject("Your OTP Verification Code")
      |> Swoosh.Email.html_body("""
      <div style="font-family: Arial, sans-serif; max-width: 600px; margin: 0 auto;">
        <h2>Welcome to Przma!</h2>
        <p>Hello #{user.username},</p>
        <p>Thank you for registering with Przma. To complete your account verification, please use the OTP code below:</p>

        <div style="background-color: #f8f9fa; padding: 20px; text-align: center; margin: 20px 0; border-radius: 8px;">
          <h1 style="color: #4f46e5; font-size: 32px; margin: 0; letter-spacing: 4px;">#{otp_code}</h1>
        </div>

        <p>Alternatively, you can verify your account by clicking the link below:</p>
        <p><a href="#{otp_url}" style="color: #4f46e5;">Verify OTP</a></p>

        <p><strong>This OTP expires in 5 minutes.</strong></p>

        <p>If you didn't create an account with us, please ignore this email.</p>

        <hr style="border: none; border-top: 1px solid #eee; margin: 30px 0;">
        <p style="color: #666; font-size: 14px;">
          This is an automated message from Przma. Please do not reply to this email.
        </p>
      </div>
      """)

    case Przma.Mailer.deliver(email) do
      {:ok, _response} ->
        IO.puts("OTP email sent successfully to #{user.email}")
        :ok
      {:error, reason} ->
        IO.puts("Failed to send OTP email: #{inspect(reason)}")
        {:error, reason}
    end
  rescue
    error ->
      IO.puts("Error sending OTP email: #{inspect(error)}")
      {:error, error}
  end

  @doc """
  Resends OTP to user.
  """
  def resend_otp(%User{} = user) do
    case generate_and_update_otp(user) do
      {:ok, updated_user} ->
        send_otp_email(updated_user, updated_user.otp_code)
        {:ok, updated_user}

      {:error, _changeset} = error ->
        error
    end
  end

  def resend_otp(user_id) when is_binary(user_id) do
    case get_user(user_id) do
      {:ok, user} -> resend_otp(user)
      error -> error
    end
  end

  # ============================================================================
  # PRIVATE FUNCTIONS
  # ============================================================================

  defp apply_member_filters(query, filters) do
    Enum.reduce(filters, query, fn
      {:status, status}, q -> from m in q, where: m.status == ^status
      {:role, _role}, q -> q
      _, q -> q
    end)
  end

  defp generate_invitation_token do
    :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
  end
end

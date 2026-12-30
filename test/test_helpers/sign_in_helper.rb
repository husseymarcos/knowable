module SignInHelper
  def sign_in_as(user)
    patch magic_link_path(MagicLink.issue_for(user))
    follow_redirect!
  end
end

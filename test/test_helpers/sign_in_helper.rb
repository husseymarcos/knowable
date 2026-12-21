module SignInHelper
  def sign_in_as(user)
    get magic_link_path(MagicLink.issue_for(user))
    follow_redirect!
  end
end

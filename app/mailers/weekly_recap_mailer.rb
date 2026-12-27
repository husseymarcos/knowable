class WeeklyRecapMailer < ApplicationMailer
  def recap(user)
    @user = user
    @courses = user.courses.with_card_counts.reverse_chronologically.to_a
    @url = course_url(@courses.first)

    mail(to: user.email, subject: "Your week in Knowable")
  end
end

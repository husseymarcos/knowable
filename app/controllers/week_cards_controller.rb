class WeekCardsController < ApplicationController
  def update
    Current.user.update!(week_card_hidden_on: Current.study_clock.today)

    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove_all(".week-card") }
      format.html { redirect_back fallback_location: home_path, status: :see_other }
    end
  end
end

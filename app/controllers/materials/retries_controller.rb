class Materials::RetriesController < ApplicationController
  def create
    material = Current.user.materials.find(params[:material_id])

    if material.retry_later
      redirect_to return_path, notice: "Trying that source again."
    else
      redirect_to return_path, alert: "That source no longer needs attention."
    end
  end

  private
    # A student part-way through onboarding has to land back on the step they started from, or
    # the retry looks like it did nothing.
    def return_path
      params[:return_to] == "onboarding" ? onboarding_path : home_path
    end
end

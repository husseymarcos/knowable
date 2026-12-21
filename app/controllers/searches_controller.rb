class SearchesController < ApplicationController
  def show
    search = CommandSearch.new(Current.user, params[:q])
    response.headers["Cache-Control"] = "no-store"
    render partial: "shared/command_results", locals: { search:, courses: search.courses, lessons: search.lessons }
  end
end

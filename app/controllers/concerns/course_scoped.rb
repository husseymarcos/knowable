module CourseScoped
  extend ActiveSupport::Concern

  private
    def set_course
      @course = Current.user.courses.find(params[:course_id])
    end
end

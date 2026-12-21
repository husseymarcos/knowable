# A record the study planner reads. Each model names the attributes the planner
# depends on and whose plan they belong to; saving a change to one of them, or
# destroying the record, marks that student's schedule stale through
# StudySchedule.invalidate. Inside StudySchedule.batch the rebuild waits until
# the batch ends, so an operation that touches many inputs rebuilds once.
#
# A record destroyed through its parent's association is skipped: the parent's
# own destroy, or the user's, already covers it.
module ScheduleInput
  extend ActiveSupport::Concern

  class_methods do
    # +owner+ returns the student whose plan the record belongs to.
    # +on: :update+ ignores creation, for records that start without a plan.
    # +destroy: false+ is for the owner itself, whose plan goes with it.
    def schedule_inputs(*attributes, owner:, on: :save, destroy: true)
      fields = attributes.flatten.map(&:to_s).freeze
      invalidate = -> { StudySchedule.invalidate(instance_exec(&owner)) }

      public_send(on == :update ? :after_update : :after_save, invalidate, if: -> { saved_changes.keys.intersect?(fields) })
      after_destroy invalidate, unless: :destroyed_by_association if destroy
    end
  end
end

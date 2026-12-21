module ReminderDeliveryClaimable
  def claim(**attributes)
    create!(**attributes)
    true
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::InvalidForeignKey
    false
  end

  def release(**attributes)
    where(**attributes).delete_all
  end
end

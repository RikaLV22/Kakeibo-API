class AccountOperation < ApplicationRecord
  belongs_to :user

  belongs_to :account,
             class_name: "Account",
             optional: true

  belongs_to :from_account,
             class_name: "Account",
             optional: true

  belongs_to :to_account,
             class_name: "Account",
             optional: true

  validates :operation_type,
            inclusion: {
              in: %w[deposit withdrawal transfer]
            }

  validates :amount,
            numericality: {
              greater_than: 0
            }
end

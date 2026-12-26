# frozen_string_literal: true

# What the current request is about. Empty in jobs and in requests without a signed-in user.
class Current < ActiveSupport::CurrentAttributes
  attribute :user
end

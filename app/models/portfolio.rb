class Portfolio < ApplicationRecord
  has_many :companies
  belongs_to :user
end

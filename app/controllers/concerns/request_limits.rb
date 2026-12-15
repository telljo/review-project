# frozen_string_literal: true

module RequestLimits
  extend ActiveSupport::Concern

  # Keep counters separate from the search cache and share them across Fly machines.
  STORE = if Rails.env.production?
            shared = ActiveSupport::Cache::RedisCacheStore.new(url: ENV.fetch('REDIS_URL'), namespace: 'bookshelf:limits')
            RequestLimitStore.new(shared)
          else
            ActiveSupport::Cache::MemoryStore.new
          end

  LIMITS = {
    login: [10, 1.minute],
    signup: [5, 1.hour],
    search: [30, 1.minute],
    reviews: [20, 1.minute],
    collection: [60, 1.minute]
  }.freeze

  class_methods do
    def limit_requests(scope, only:, by: :client_address)
      count, period = LIMITS.fetch(scope)
      rate_limit to: count, within: period, scope:, only:, by:, store: STORE,
                 with: -> { request_limit_reached(scope, period) }
    end
  end

  private

  def client_address
    request.remote_ip
  end

  def reader_id
    current_user.id
  end

  def request_limit_reached(scope, period)
    response.set_header('Retry-After', period.to_i.to_s)
    response.set_header('Cache-Control', 'no-store')
    Rails.logger.warn("Request limit reached for #{scope}")
    message = "Too many requests. Please try again in #{helpers.distance_of_time_in_words(period.to_i)}."
    if request.format.turbo_stream?
      flash.now[:alert] = message
      render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash'), status: :too_many_requests
    else
      render 'shared/request_limit', formats: [:html], locals: { message: }, status: :too_many_requests
    end
  end
end

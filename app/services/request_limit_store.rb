# frozen_string_literal: true

# RedisCacheStore returns nil when Redis is unavailable. Continue counting
# on each server until the shared store recovers.
class RequestLimitStore
  def initialize(shared)
    @shared = shared
    @local = ActiveSupport::Cache::MemoryStore.new
  end

  def increment(...)
    @shared.increment(...) || @local.increment(...)
  end
end

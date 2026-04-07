defmodule LoomEx.LLM.RetryTest do
  use ExUnit.Case, async: true

  alias LoomEx.LLM.Retry

  test "retryable? returns true for 429" do
    assert Retry.retryable?({:http_error, 429, ""})
  end

  test "retryable? returns true for 503" do
    assert Retry.retryable?({:http_error, 503, ""})
  end

  test "retryable? returns true for 529" do
    assert Retry.retryable?({:http_error, 529, ""})
  end

  test "retryable? returns false for 400" do
    refute Retry.retryable?({:http_error, 400, "bad request"})
  end

  test "retryable? returns false for 401" do
    refute Retry.retryable?({:http_error, 401, "unauthorized"})
  end

  test "retryable? returns false for 404" do
    refute Retry.retryable?({:http_error, 404, "not found"})
  end

  test "retryable? returns true for transport errors" do
    assert Retry.retryable?(%Req.TransportError{reason: :closed})
  end

  test "retryable? returns true for timeout" do
    assert Retry.retryable?(:timeout)
  end

  test "retryable? returns false for unknown errors" do
    refute Retry.retryable?(:something_else)
    refute Retry.retryable?("random error")
  end
end

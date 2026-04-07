defmodule LoomEx.Models.Model do
  @moduledoc """
  Model metadata struct populated from models.dev registry.
  """

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t() | nil,
          provider: String.t(),
          family: String.t() | nil,
          context_window: pos_integer() | nil,
          max_input: pos_integer() | nil,
          max_output: pos_integer() | nil,
          cost_per_1m_input: float() | nil,
          cost_per_1m_output: float() | nil,
          cost_per_1m_cache_read: float() | nil,
          supports_tools: boolean(),
          supports_reasoning: boolean(),
          supports_attachments: boolean(),
          supports_structured_output: boolean(),
          input_modalities: [String.t()],
          output_modalities: [String.t()]
        }

  defstruct [
    :id,
    :name,
    :provider,
    :family,
    :context_window,
    :max_input,
    :max_output,
    :cost_per_1m_input,
    :cost_per_1m_output,
    :cost_per_1m_cache_read,
    supports_tools: false,
    supports_reasoning: false,
    supports_attachments: false,
    supports_structured_output: false,
    input_modalities: ["text"],
    output_modalities: ["text"]
  ]

  @doc """
  Parse a model entry from the models.dev JSON format.
  """
  @spec from_json(String.t(), map(), String.t()) :: t()
  def from_json(model_id, data, provider_id) do
    %__MODULE__{
      id: model_id,
      name: data["name"],
      provider: provider_id,
      family: data["family"],
      context_window: get_in(data, ["limit", "context"]),
      max_input: get_in(data, ["limit", "input"]),
      max_output: get_in(data, ["limit", "output"]),
      cost_per_1m_input: get_in(data, ["cost", "input"]),
      cost_per_1m_output: get_in(data, ["cost", "output"]),
      cost_per_1m_cache_read: get_in(data, ["cost", "cache_read"]),
      supports_tools: data["tool_call"] == true,
      supports_reasoning: data["reasoning"] == true,
      supports_attachments: data["attachment"] == true,
      supports_structured_output: data["structured_output"] == true,
      input_modalities: get_in(data, ["modalities", "input"]) || ["text"],
      output_modalities: get_in(data, ["modalities", "output"]) || ["text"]
    }
  end
end

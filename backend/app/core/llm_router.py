"""Provider-agnostic LLMProvider Protocol, ModelRouter, and GeminiProvider (httpx async)."""
from __future__ import annotations

import json
from typing import Any, Literal, Protocol

import httpx
from pydantic import BaseModel, Field

from app.core.config import Settings
from app.core.logging import get_logger

logger = get_logger("app.llm_router")

LogicalLLMTask = Literal[
    "translation",
    "absa_fallback",
    "observation_namer",
    "story_synthesizer",
    "lyra_agent_planner",
    "lyra_agent_synthesizer",
    "smoke_test",
]


class LLMMessage(BaseModel):
    role: Literal["user", "model", "assistant"]
    content: str


class LLMRequest(BaseModel):
    task: LogicalLLMTask = "smoke_test"
    system_prompt: str | None = None
    messages: list[LLMMessage]
    temperature: float = Field(default=0.0, ge=0.0, le=2.0)
    max_output_tokens: int = Field(default=1024, ge=1, le=8192)
    json_mode: bool = False
    json_schema: dict[str, Any] | None = None
    model_override: str | None = None


class LLMResponse(BaseModel):
    provider: str
    model: str
    content: str
    parsed_json: dict[str, Any] | list[Any] | None = None
    tokens_input: int = 0
    tokens_output: int = 0
    finish_reason: str | None = None


class LLMProvider(Protocol):
    provider_name: str
    default_model: str

    async def generate(self, request: LLMRequest) -> LLMResponse: ...
    async def aclose(self) -> None: ...


class GeminiProvider:
    """Calls Google Gemini REST API over async httpx using GEMINI_API_KEY & GEMINI_MODEL."""

    provider_name = "gemini"
    BASE_URL = "https://generativelanguage.googleapis.com/v1beta/models"

    def __init__(self, api_key: str, default_model: str, timeout: float = 45.0) -> None:
        self._api_key = api_key
        self.default_model = default_model
        self._client = httpx.AsyncClient(timeout=timeout)

    async def generate(self, request: LLMRequest) -> LLMResponse:
        model = request.model_override or self.default_model
        url = f"{self.BASE_URL}/{model}:generateContent"

        contents = [
            {
                "role": "model" if msg.role in ("model", "assistant") else "user",
                "parts": [{"text": msg.content}],
            }
            for msg in request.messages
        ]

        generation_config: dict[str, Any] = {
            "temperature": request.temperature,
            "maxOutputTokens": request.max_output_tokens,
        }
        if request.json_mode:
            generation_config["responseMimeType"] = "application/json"
            if request.json_schema is not None:
                generation_config["responseSchema"] = request.json_schema

        payload: dict[str, Any] = {
            "contents": contents,
            "generationConfig": generation_config,
        }
        if request.system_prompt:
            payload["systemInstruction"] = {"parts": [{"text": request.system_prompt}]}

        response = await self._client.post(
            url,
            params={"key": self._api_key},
            headers={"Content-Type": "application/json"},
            json=payload,
        )
        response.raise_for_status()
        data = response.json()

        candidates = data.get("candidates") or []
        text_parts: list[str] = []
        finish_reason: str | None = None
        if candidates:
            finish_reason = candidates[0].get("finishReason")
            parts = candidates[0].get("content", {}).get("parts", [])
            text_parts = [p.get("text", "") for p in parts if "text" in p]
        content = "".join(text_parts).strip()

        parsed_json: dict[str, Any] | list[Any] | None = None
        if request.json_mode and content:
            parsed_json = json.loads(content)

        usage = data.get("usageMetadata", {})
        return LLMResponse(
            provider=self.provider_name,
            model=model,
            content=content,
            parsed_json=parsed_json,
            tokens_input=int(usage.get("promptTokenCount", 0)),
            tokens_output=int(usage.get("candidatesTokenCount", 0)),
            finish_reason=finish_reason,
        )

    async def aclose(self) -> None:
        await self._client.aclose()


class ModelRouter:
    """
    Central provider-agnostic LLM router enforcing ZDR configuration and task routing.
    Swap providers via LLM_PROVIDER without touching any domain or AI pipeline code.
    """

    def __init__(self, settings: Settings, providers: dict[str, LLMProvider] | None = None) -> None:
        self._settings = settings
        self._providers: dict[str, LLMProvider] = providers or {}
        if "gemini" not in self._providers:
            self._providers["gemini"] = GeminiProvider(
                api_key=settings.gemini_api_key.get_secret_value(),
                default_model=settings.gemini_model,
            )

    @property
    def active_provider_name(self) -> str:
        return self._settings.llm_provider

    def get_provider(self, provider_name: str | None = None) -> LLMProvider:
        target = provider_name or self._settings.llm_provider
        if target not in self._providers:
            raise ValueError(
                f"LLM provider '{target}' is not registered. Registered: {sorted(self._providers)}"
            )
        return self._providers[target]

    def register_provider(self, name: str, provider: LLMProvider) -> None:
        self._providers[name] = provider

    async def generate(
        self,
        request: LLMRequest,
        provider_override: str | None = None,
    ) -> LLMResponse:
        provider = self.get_provider(provider_override)
        result = await provider.generate(request)
        logger.info(
            "llm_generation_complete",
            task=request.task,
            provider=result.provider,
            model=result.model,
            tokens_input=result.tokens_input,
            tokens_output=result.tokens_output,
        )
        return result

    async def aclose(self) -> None:
        for provider in self._providers.values():
            await provider.aclose()

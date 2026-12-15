
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FuturesTimeoutError
import time
import httpx

from app.services.llm_provider import LLMProvider


class GeminiProvider(LLMProvider):
    """Adaptador HTTP para la API de Google Gemini."""

    BASE_URL = (
        "https://generativelanguage.googleapis.com/v1beta/models"
    )

    def __init__(
        self,
        *,
        api_key: str,
        model: str,
        timeout_seconds: int = 30,
        max_input_chars: int = 16000,
        max_output_tokens: int | None = None,
    ):
        if not api_key.strip():
            raise ValueError("Gemini API key is required")

        if not model.strip():
            raise ValueError("Gemini model is required")

        if not 1 <= timeout_seconds <= 120:
            raise ValueError("Invalid Gemini timeout")

        if max_input_chars < 1:
            raise ValueError("Invalid Gemini max_input_chars")

        if max_output_tokens is not None and max_output_tokens < 1:
            raise ValueError("Invalid Gemini max_output_tokens")

        self._api_key = api_key
        self.model = model
        self.timeout_seconds = timeout_seconds
        self.max_input_chars = max_input_chars
        self.max_output_tokens = max_output_tokens
        self.pending_local_future = None

    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        response_schema: dict | None = None,
    ) -> str:
        total_chars = len(system_prompt) + len(user_prompt)
        if total_chars > self.max_input_chars:
            raise ValueError("AI prompt exceeds maximum allowed length")
        self.pending_local_future = None

        url = (
            f"{self.BASE_URL}/{self.model}:generateContent"
        )

        generation_config: dict = {}
        if self.max_output_tokens is not None:
            generation_config["maxOutputTokens"] = self.max_output_tokens
        if response_schema is not None:
            generation_config["responseMimeType"] = "application/json"
            generation_config["responseJsonSchema"] = response_schema

        payload = {
            "systemInstruction": {
                "parts": [
                    {"text": system_prompt},
                ],
            },
            "contents": [
                {
                    "role": "user",
                    "parts": [
                        {"text": user_prompt},
                    ],
                }
            ],
        }
        if generation_config:
            payload["generationConfig"] = generation_config

        total_timeout = float(self.timeout_seconds)
        deadline = time.monotonic() + total_timeout
        client_timeout = httpx.Timeout(
            timeout=total_timeout,
            connect=min(10.0, total_timeout),
            read=total_timeout,
            write=min(10.0, total_timeout),
            pool=min(5.0, total_timeout),
        )

        try:
            with httpx.Client(timeout=client_timeout) as client:
                def _do_post():
                    return client.post(
                        url,
                        headers={
                            "x-goog-api-key": self._api_key,
                            "Content-Type": "application/json",
                        },
                        json=payload,
                    )

                pool = ThreadPoolExecutor(max_workers=1)
                future = pool.submit(_do_post)
                try:
                    response = future.result(timeout=total_timeout)
                except FuturesTimeoutError:
                    # Force-close the local HTTP client socket immediately on total wall-clock timeout.
                    try:
                        client.close()
                    except Exception:
                        pass
                    pool.shutdown(wait=False, cancel_futures=True)
                    if not future.done():
                        self.pending_local_future = future
                    raise httpx.TimeoutException("Gemini request exceeded total wall-clock deadline") from None
                else:
                    pool.shutdown(wait=False)

                if time.monotonic() > deadline:
                    raise httpx.TimeoutException("Gemini request exceeded total wall-clock deadline")

                response.raise_for_status()
                data = response.json()

        except httpx.TimeoutException:
            raise RuntimeError(
                "Gemini request timed out"
            ) from None

        except httpx.HTTPStatusError as exc:
            raise RuntimeError(
                f"Gemini API returned HTTP {exc.response.status_code}"
            ) from None

        except httpx.RequestError:
            raise RuntimeError(
                "Unable to connect to Gemini API"
            ) from None

        except ValueError:
            raise RuntimeError(
                "Gemini API returned invalid JSON"
            ) from None

        try:
            candidates = data["candidates"]
            parts = candidates[0]["content"]["parts"]

            result = "\n".join(
                part["text"]
                for part in parts
                if isinstance(part.get("text"), str)
            ).strip()

        except (KeyError, IndexError, TypeError):
            raise RuntimeError(
                "Invalid Gemini response structure"
            ) from None

        if not result:
            raise RuntimeError(
                "Gemini returned an empty explanation"
            )

        return result

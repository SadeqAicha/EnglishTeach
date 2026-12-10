import json
import re
import requests
from django.conf import settings


class AIUnavailableError(Exception):
    pass


# ── Groq API ──────────────────────────────────────────────────────────────────

GROQ_API_URL = "https://api.groq.com/openai/v1/chat/completions"
GROQ_MODEL   = "openai/gpt-oss-20b"   # disponible sur cette clé Groq


def _build_prompt(topic: str, level: str, question_type: str, question_count: int) -> str:
    type_instructions = {
        "multiple_choice": (
            "Each question must have exactly 4 answer options (A, B, C, D). "
            "Return options as a JSON array of strings."
        ),
        "true_false": (
            "Each question must have exactly 2 options: [\"True\", \"False\"]. "
            "The correct_answer must be either \"True\" or \"False\"."
        ),
        "fill_in_the_blank": (
            "Each question is a sentence with a blank (use ___). "
            "No options needed — set options to null. "
            "correct_answer is the word/phrase that fills the blank."
        ),
    }
    type_hint = type_instructions.get(question_type, type_instructions["multiple_choice"])

    return f"""You are an expert English language teacher creating a quiz.

Generate exactly {question_count} English quiz questions about: "{topic}"
CEFR level: {level}
Question type: {question_type}

Rules:
- {type_hint}
- All questions must be in English.
- Difficulty must match CEFR level {level}.
- correct_answer must exactly match one of the options (for multiple_choice and true_false).
- Return ONLY a valid JSON array — no markdown, no explanation, no extra text.

JSON format:
[
  {{
    "prompt": "Question text here",
    "correct_answer": "The correct answer",
    "options": ["Option1", "Option2", "Option3", "Option4"]
  }}
]"""


def generate_quiz(topic: str, level: str, question_type: str, question_count: int) -> dict:
    """
    Call Groq API to generate quiz questions.
    Returns dict with 'questions' list and optional 'warning'.
    Raises AIUnavailableError if the service is unreachable or key is missing.
    """
    api_key = getattr(settings, 'AI_API_KEY', '').strip()
    if not api_key:
        raise AIUnavailableError('No Groq API key configured (AI_API_KEY).')

    payload = {
        "model": GROQ_MODEL,
        "messages": [
            {
                "role": "system",
                "content": "You are a helpful English language teacher. Always respond with valid JSON only.",
            },
            {
                "role": "user",
                "content": _build_prompt(topic, level, question_type, question_count),
            },
        ],
        "temperature": 0.7,
        "max_tokens": 4096,
    }

    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }

    try:
        resp = requests.post(
            GROQ_API_URL,
            json=payload,
            headers=headers,
            timeout=getattr(settings, 'AI_REQUEST_TIMEOUT', 30),
        )
        resp.raise_for_status()
    except requests.ConnectionError:
        raise AIUnavailableError('Cannot reach Groq API.')
    except requests.Timeout:
        raise AIUnavailableError('Groq API timed out.')
    except requests.HTTPError as e:
        # Surface Groq error message if available
        try:
            detail = resp.json().get('error', {}).get('message', str(e))
        except Exception:
            detail = str(e)
        raise AIUnavailableError(f'Groq API error: {detail}')

    # Extract text content
    try:
        content = resp.json()['choices'][0]['message']['content'].strip()
    except (KeyError, IndexError) as e:
        raise AIUnavailableError(f'Unexpected Groq response format: {e}')

    # Parse JSON — strip markdown fences if present
    questions = _parse_questions(content)

    result: dict = {'questions': questions}
    if len(questions) < question_count:
        result['warning'] = (
            f'Only {len(questions)} of {question_count} questions could be generated.'
        )

    return result


def _parse_questions(content: str) -> list:
    """Extract a JSON array from the LLM response, tolerating markdown fences."""
    # Strip ```json ... ``` or ``` ... ```
    content = re.sub(r'^```(?:json)?\s*', '', content, flags=re.MULTILINE)
    content = re.sub(r'\s*```$', '', content, flags=re.MULTILINE)
    content = content.strip()

    # Find the first [ ... ] array in the response
    match = re.search(r'\[.*\]', content, re.DOTALL)
    if match:
        content = match.group(0)

    try:
        data = json.loads(content)
    except json.JSONDecodeError as e:
        raise AIUnavailableError(f'Could not parse Groq response as JSON: {e}')

    if not isinstance(data, list):
        raise AIUnavailableError('Groq returned unexpected JSON structure (expected array).')

    # Validate and normalise each question
    questions = []
    for item in data:
        if not isinstance(item, dict):
            continue
        prompt = str(item.get('prompt') or item.get('question') or '').strip()
        correct = str(item.get('correct_answer') or item.get('answer') or '').strip()
        options = item.get('options')
        if isinstance(options, list):
            options = [str(o).strip() for o in options if str(o).strip()]
        else:
            options = None

        if not prompt or not correct:
            continue

        questions.append({
            'prompt': prompt,
            'correct_answer': correct,
            'options': options,
        })

    return questions


def generate_lesson(description: str, level: str = 'B1') -> dict:
    """
    Call Groq API to generate a structured English lesson with editor blocks.
    Returns dict with 'title', 'description', and 'sections' list.
    Raises AIUnavailableError if the service is unreachable or key is missing.
    """
    api_key = getattr(settings, 'AI_API_KEY', '').strip()
    if not api_key:
        raise AIUnavailableError('No Groq API key configured (AI_API_KEY).')

    prompt = f"""You are an expert English language teacher designing a focused, engaging lesson.

Lesson request / description: "{description}"
CEFR level: {level}

Generate a complete, structured English lesson tailored to level {level}.
Return ONLY a valid JSON object (no markdown fences, no extra text) with this schema:
{{
  "title": "Short engaging lesson title (max 70 chars)",
  "description": "1-2 sentence summary of what students will learn",
  "sections": [ ... ]
}}

Each section must have a "type" chosen from the list below.
Adapt the number of sections, structure, and depth naturally to the scope and complexity of the request (a focused topic may need 3–4 rich sections; a broad or comprehensive topic may need 6–9 sections). Do NOT follow a fixed template or force all types.

Available section types and their fields:
- "section"    : explanation, context, examples, or common mistakes → fields: title (str), body (str)
- "grammar"    : grammar rule with usage & clear example sentences  → fields: title (str), rule (str)
- "vocabulary" : key vocabulary or expressions                      → fields: title (str), items: [{{"word": str, "definition": str}}]
- "fill_gaps"  : fill-in-the-blank practice                         → fields: title (str), items: [{{"before": str, "answer": str, "after": str, "hint": str}}]
- "dialogue"   : natural model dialogue                             → fields: title (str), lines: [{{"speaker": str, "text": str}}]
- "reading"    : reading passage + comprehension questions          → fields: title (str), text (str), questions: [str]

Guidelines:
- Make the lesson complete, clear, and tailored to CEFR level {level} (thorough explanations, concrete examples, usage nuances, common mistakes when helpful).
- Use ONLY the section types that directly match what the teacher asked for — never add extra block types just to fill space.
- Do NOT include "dialogue" unless the teacher explicitly asks for a dialogue or the topic is specifically about conversation/speaking.
- Do NOT include "reading" unless the teacher explicitly asks for a reading passage/comprehension text.
- Vary the depth, number of sections, and length naturally according to the scope of the request."""

    payload = {
        "model": GROQ_MODEL,
        "messages": [
            {
                "role": "system",
                "content": "You are an expert English teacher. Always respond with valid JSON only, escaping all double quotes inside strings.",
            },
            {
                "role": "user",
                "content": prompt,
            },
        ],
        "response_format": {"type": "json_object"},
        "temperature": 0.75,
        "max_tokens": 4096,
    }

    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }

    try:
        resp = requests.post(
            GROQ_API_URL,
            json=payload,
            headers=headers,
            timeout=getattr(settings, 'AI_REQUEST_TIMEOUT', 30),
        )
        resp.raise_for_status()
    except requests.ConnectionError:
        raise AIUnavailableError('Cannot reach Groq API.')
    except requests.Timeout:
        raise AIUnavailableError('Groq API timed out.')
    except requests.HTTPError as e:
        try:
            detail = resp.json().get('error', {}).get('message', str(e))
        except Exception:
            detail = str(e)
        raise AIUnavailableError(f'Groq API error: {detail}')

    try:
        content = resp.json()['choices'][0]['message']['content'].strip()
    except (KeyError, IndexError) as e:
        raise AIUnavailableError(f'Unexpected Groq response format: {e}')

    content = re.sub(r'^```(?:json)?\s*', '', content, flags=re.MULTILINE)
    content = re.sub(r'\s*```$', '', content, flags=re.MULTILINE).strip()
    match = re.search(r'\{.*\}', content, re.DOTALL)
    if match:
        content = match.group(0)
    # Remove trailing commas before } or ] that LLMs occasionally emit
    content = re.sub(r',\s*([}\]])', r'\1', content)

    try:
        data = json.loads(content, strict=False)
    except json.JSONDecodeError as e:
        raise AIUnavailableError(f'Could not parse Groq response as JSON: {e}')

    if not isinstance(data, dict) or not isinstance(data.get('sections'), list):
        raise AIUnavailableError('Groq returned unexpected lesson structure.')

    return {
        'title': str(data.get('title') or 'Generated Lesson').strip()[:120],
        'description': str(data.get('description') or '').strip()[:300],
        'sections': data['sections'],
    }

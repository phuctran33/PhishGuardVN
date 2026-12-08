"""Versioned product decisions over the released model and URL-only evidence."""
from dataclasses import dataclass
from math import isfinite

POLICY_VERSION = "url-risk-v1"
BRAND_CAPABILITIES = ("url_structure", "brand_direct", "brand_compound", "brand_typo", "brand_skeleton")


@dataclass(frozen=True, slots=True)
class ModelSignal:
    version: str
    phishing: bool
    score: float
    threshold: float

    @property
    def valid(self) -> bool:
        return (isfinite(self.score) and 0 <= self.score <= 1
                and isfinite(self.threshold) and 0 <= self.threshold <= 1
                and self.phishing == (self.score >= self.threshold))


@dataclass(frozen=True, slots=True)
class InspectionSignal:
    version: str
    complete: bool
    capabilities: tuple[str, ...]
    credential_brand_ids: tuple[str, ...] = ()
    scope_limits: tuple[str, ...] = ()

    @classmethod
    def from_web(cls, inspection: dict):
        return cls(inspection["inspection_engine_version"], inspection["inspection_complete"],
                   BRAND_CAPABILITIES, tuple(inspection["credential_brand_ids"]),
                   tuple(inspection["scope_limits"]))


def assess_risk(model: ModelSignal | None, inspection: InspectionSignal | None,
                *, hostname: str | None = None, invalid_input: bool = False,
                experimental_brand: bool = False, research_threshold: float | None = None) -> dict:
    """The optional score boundary is for an already selected, engine-specific research arm."""
    version = POLICY_VERSION
    if experimental_brand:
        version += "+brand-preview"
    if research_threshold is not None:
        version += "+score-study"
    valid_model = model is not None and model.valid
    complete = inspection is not None and inspection.complete
    brands = inspection.credential_brand_ids if inspection is not None else ()
    reasons = []
    if invalid_input:
        level = "inconclusive"
        reasons.append("invalid_url")
    else:
        if valid_model and model.phishing:
            level = "high_risk"
            reasons.append("model_threshold")
        elif not valid_model:
            level = "inconclusive"
            reasons.append("model_unavailable" if model is None else "model_result_invalid")
        elif research_threshold is not None and not 0 <= research_threshold < model.threshold:
            level = "inconclusive"
            reasons.append("assessment_unavailable")
        elif research_threshold is not None and model.score >= research_threshold:
            level = "caution"
            reasons.append("model_caution_band")
        elif brands:
            level = "caution" if experimental_brand else "inconclusive"
        elif complete:
            level = "no_clear_signal"
            reasons.append("no_evidence_in_scope")
        else:
            level = "inconclusive"
        if brands:
            reasons.append("brand_credential_cue")
        if not complete:
            reasons.append("inspection_partial" if inspection is not None else "inspection_unavailable")

    return {
        "risk_level": level,
        "risk_reasons": reasons,
        "hostname": hostname,
        "inspection_complete": complete and valid_model and not invalid_input,
        "policy_version": version,
        "model_version": model.version if valid_model else None,
        "inspection_engine_version": inspection.version if inspection is not None else None,
        "capabilities": (["model"] if valid_model else []) + (list(inspection.capabilities) if inspection else []),
        "scope_limits": list(inspection.scope_limits) if inspection is not None else [],
        "brand_ids": list(brands),
    }

"""Generate an English reading note from the cited excerpts of one curriculum branch."""

import re

MODEL = "google/flan-t5-base"
REVISION = "7bcac572ce56db69c1ea7c8af255c5d7c9672fc2"


def readable_summary(text):
    """Detect empty prose, echoed questions, repeated sentences and stitched source labels."""
    words = set(re.findall(r"[a-z]+", text.lower()))
    sentences = [s.strip().lower() for s in re.split(r"[.!?]+", text) if s.strip()]
    return (len(words) >= 5 and not text.rstrip().endswith("?")
            and len(sentences) == len(set(sentences))
            and not re.search(r"\b\d{4}\.\d{4,5}v\d+:", text))


def summarize(groups):
    import torch
    from transformers import AutoModelForSeq2SeqLM, AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(MODEL, revision=REVISION)
    model = AutoModelForSeq2SeqLM.from_pretrained(MODEL, revision=REVISION, use_safetensors=True).eval()
    with torch.inference_mode():
        for track, topics in groups.items():
            for name, group in topics.items():
                if not group["evidence"]:
                    continue
                prompt = (f"Research topic: {track} / {name}. {group['question']}\n"
                          "Summarize what the following evidence supports in one short English paragraph. "
                          "Use only the excerpts. Preserve uncertainty.\n")
                sources = []
                for paper, note in group["evidence"].items():
                    candidate = prompt + f"\n{paper}: {note['excerpt']}\n"
                    if not sources or len(tokenizer.encode(candidate)) <= 512:
                        prompt = candidate
                        sources.append(paper)
                # Retry a degenerate multi-source response with one excerpt. Its
                # provenance must then name only the paper used on that attempt.
                single = group["evidence"][sources[0]]["excerpt"]
                for instruction, cited in [(prompt, sources), (f"Summarize: {single}", sources[:1])]:
                    tokens = tokenizer(instruction, return_tensors="pt", truncation=True, max_length=512)
                    output = model.generate(**tokens, max_new_tokens=90, num_beams=3,
                                            no_repeat_ngram_size=4, do_sample=False)
                    text = tokenizer.decode(output[0], skip_special_tokens=True).strip()
                    if readable_summary(text):
                        group["summary"] = dict(text=text, model=MODEL, revision=REVISION, papers=cited)
                        break
                else:
                    group["summary_status"] = "unavailable"

"""Generate an English reading note from the cited excerpts of one curriculum branch."""

MODEL = "google/flan-t5-base"
REVISION = "7bcac572ce56db69c1ea7c8af255c5d7c9672fc2"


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
                    if len(tokenizer.encode(candidate)) <= 512:
                        prompt = candidate
                        sources.append(paper)
                if not sources:
                    raise ValueError(f"Evidence exceeds model input budget for {track} / {name}")
                tokens = tokenizer(prompt, return_tensors="pt")
                output = model.generate(**tokens, max_new_tokens=90, num_beams=3, do_sample=False)
                text = tokenizer.decode(output[0], skip_special_tokens=True).strip()
                if not text:
                    raise ValueError(f"Empty model summary for {track} / {name}")
                group["summary"] = dict(text=text, model=MODEL, revision=REVISION, papers=sources)

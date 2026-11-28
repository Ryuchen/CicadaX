"""Persistence rules shared by research tasks and their historical records."""

from datetime import datetime, timezone


def upsert_paper(collection, paper, markdown_path, image_paths):
    from pymongo.errors import DuplicateKeyError

    identifier = paper["arxiv_id"]
    values = {
        **paper,
        "processed_at": datetime.now(timezone.utc),
        "local_markdown_path": str(markdown_path),
        "local_image_paths": image_paths,
        "status": "converted_successfully",
    }
    values.pop("_id", None)
    # Existing documents may have an ObjectId. New records use the arXiv ID.
    key = {"arxiv_id": identifier}
    try:
        collection.update_one(key, {"$set": values, "$setOnInsert": {"_id": identifier}}, upsert=True)
    except DuplicateKeyError:
        if not collection.update_one(key, {"$set": values}).matched_count:
            raise


def insert_dated_sample(database, collection, sample):
    database.insert(collection, {**sample, "generate_date": datetime.now().date().isoformat()})

typedef Json = Map<String, dynamic>;

class Passage {
  const Passage(
    this.title,
    this.text, [
    this.url,
    this.origin,
    this.paragraphDigest,
  ]);
  final String? url, origin, paragraphDigest;
  Json toJson() => {
    "title": title,
    "text": text,
    if (url != null) "url": url,
    if (origin != null) "origin": origin,
    if (paragraphDigest != null) 'paragraphDigest': paragraphDigest,
  };
  factory Passage.fromJson(Json data) => Passage(
    data["title"],
    data["text"],
    data["url"],
    data["origin"],
    data['paragraphDigest'],
  );
  final String title;
  final String text;
}

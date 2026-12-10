# Private records are validated before any live output is replaced.
type=="array" and all(.[];
  (.id|type=="string" and test("^[A-Za-z0-9]{16}$")) and
  (.filename == (.id+"."+.format)) and
  (.format|IN("jpg","png","webp","avif")) and
  (.original == ("/images/originals/"+.filename)) and
  (.thumbnail == ("/images/thumbnails/"+.id+".webp")) and
  (.thumbnailSmall == ("/images/thumbnails/small/"+.id+".webp")) and
  (.sha256|test("^[a-f0-9]{64}$")) and
  all(.width,.height,.bytes;type=="number" and floor==. and .>0) and
  (.category as $c|any($cats[0][];.id==$c)) and
  (.orientation|IN("landscape","portrait","square","ultrawide")) and
  (.ratio|test("^[0-9]+:[0-9]+$")) and
  (.publishedAt|test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")) and
  all(.title,.description,.author,.source,.license;type=="string" and length<=4000) and (.title|length>0) and
  (.source=="" or (.source|test("^https://[^\\s]+$"))) and
  (.tags|type=="array" and length<=100 and all(.[];type=="string" and length<=200)) and
  (.localizations|type=="object" and all(.[];type=="object" and all(keys[];IN("title","description")) and all(.[];type=="string" and length<=4000)))
) and (map(.id)|length==(unique|length)) and (map(.sha256)|length==(unique|length))

# Keep citation metadata separate from model text, which can contain "Sources:".
def texts: [.steps[]? | select(.type == "model_output") | .content[]? | select(.type == "text")];
(texts | map(.text // "") | join("")) as $answer
| (texts | map(.annotations[]? | select(.type == "url_citation") | .url // empty)
   | reduce .[] as $u ([]; if any(.[]; . == $u) then . else . + [$u] end)) as $urls
| "status=\(.status // "unknown")",
  "steps=\([.steps[]? | .type // "?"] | join(","))",
  "answer_chars=\($answer | gsub("\\s"; "") | length) citations=\($urls | length)",
  $answer,
  (if ($urls | length) > 0 then "", "Sources:", ($urls[] | "- \(.)") else empty end)

# Index 25-word windows from shared rules, then find them in project files.
# Records are four NUL-delimited fields: file, line, rule, first words.
BEGIN { FS = "[[:space:]]+"; minimum_words = 25 }

function reset_stream(    key) {
    for (key in word) delete word[key]
    for (key in line) delete line[key]
    count = 0
    last_match = 0
    last_rule = ""
}

FNR == 1 { reset_stream() }

# A standalone Markdown import is a reference, not an ordinary @mention.
# It cannot join copied text on either side of it.
mode == "project" && /^[[:space:]]*@([^[:space:]"']+[.]md|"[^"]+[.]md"|'[^']+[.]md')[[:space:]]*$/ { reset_stream(); next }

{
    for (i = 1; i <= NF; i++) {
        if ($i == "") continue
        count++
        word[count] = $i
        line[count] = FNR
        if (count >= minimum_words) {
            first = count - minimum_words + 1
            window = ""
            for (j = first; j <= count; j++)
                window = window (j == first ? "" : " ") word[j]
            if (mode != "project") {
                if (!(window in rule)) rule[window] = FILENAME
            } else if (window in rule) {
                # One finding for overlapping windows of the same copied run.
                if (last_match != count - 1 || last_rule != rule[window]) {
                    preview = ""
                    for (j = first; j < first + 8; j++)
                        preview = preview (j == first ? "" : " ") word[j]
                    printf "%s%c%d%c%s%c%s%c", FILENAME, 0, line[first], 0, rule[window], 0, preview, 0
                }
                last_match = count
                last_rule = rule[window]
            }
        }
        delete word[count - minimum_words]
        delete line[count - minimum_words]
    }
}

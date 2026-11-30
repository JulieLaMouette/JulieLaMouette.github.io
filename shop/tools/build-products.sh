#!/usr/bin/env bash
# Builds products.json from the images and optional .txt files found in products/<category>/
# Meta file format (same base name as the image):
#   name=Bol en céramique
#   name_en=Ceramic bowl   (optional)
#   bundle=3               (optional, the customer picks 3 items of the same category)
#   bundle_unique=yes      (optional, with bundle: each item can be picked only once)
#   bundle_exclude=yes     (optional, this item cannot be picked inside a bundle)
#   unavailable=yes        (optional, the item is shown as no longer available)
#   price=24.50

set -eu

# Site folder (the one holding index.html and products/): first argument if given,
# otherwise the parent of the folder containing this script
cd "${1:-$(dirname "$0")/..}"

PRODUCTS_DIR="products"
OUTPUT_FILE="products.json"

if [ ! -d "$PRODUCTS_DIR" ]; then
  echo "Error: no '$PRODUCTS_DIR' folder found in $(pwd)" >&2
  exit 1
fi

# A glob with no match expands to nothing instead of itself
shopt -s nullglob

json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

# Sets meta_name, meta_name_en and meta_price from a key=value (or key: value) file
read_meta() {
  meta_name=""
  meta_name_en=""
  meta_bundle=""
  meta_bundle_unique=""
  meta_bundle_exclude=""
  meta_unavailable=""
  meta_price=""
  [ -f "$1" ] || return 0

  local pattern='^[[:space:]]*([A-Za-z_]+)[[:space:]]*[=:][[:space:]]*(.*)$'
  local line key value
  while IFS= read -r line || [ -n "$line" ]; do
    # Tolerate Windows line endings
    line="${line%$'\r'}"
    if [[ "$line" =~ $pattern ]]; then
      key="$(printf '%s' "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]')"
      value="${BASH_REMATCH[2]}"
      # Trim trailing whitespace
      value="${value%"${value##*[![:space:]]}"}"
      case "$key" in
        name) meta_name="$value" ;;
        name_en) meta_name_en="$value" ;;
        bundle) meta_bundle="$value" ;;
        bundle_unique) meta_bundle_unique="$value" ;;
        bundle_exclude) meta_bundle_exclude="$value" ;;
        unavailable) meta_unavailable="$value" ;;
        price) meta_price="$value" ;;
      esac
    fi
  done < "$1"
}

# Prints a valid JSON number, or null when the price is missing or unreadable
format_price() {
  local price="${1//,/.}"
  # Drop currency symbols, spaces and any other non-numeric characters
  price="${price//[^0-9.]/}"
  if [ -z "$price" ] || [ "$price" = "." ]; then
    printf 'null'
  else
    awk -v value="$price" 'BEGIN { printf "%s", value + 0 }'
  fi
}

categories_json=""
category_separator=""

for category_dir in "$PRODUCTS_DIR"/*/; do
  category="$(basename "$category_dir")"
  items_json=""
  item_separator=""

  for file in "$category_dir"*; do
    [ -f "$file" ] || continue
    case "$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')" in
      *.jpg|*.jpeg|*.png|*.webp|*.gif|*.avif) ;;
      *) continue ;;
    esac

    file_name="$(basename "$file")"
    base_name="${file_name%.*}"
    meta_file="$category_dir$base_name.txt"
    read_meta "$meta_file"

    # Diagnostic mode: BUILD_PRODUCTS_DEBUG=1 bash tools/build-products.sh
    if [ "${BUILD_PRODUCTS_DEBUG:-0}" = "1" ]; then
      if [ -f "$meta_file" ]; then meta_status="found"; else meta_status="MISSING"; fi
      echo "[$meta_status] $file <- $meta_file | name='$meta_name' price='$meta_price' bundle='$meta_bundle'" >&2
    fi

    name="${meta_name:-$base_name}"
    image_path="$PRODUCTS_DIR/$category/$file_name"

    items_json="$items_json$item_separator"$'\n'"    {"$'\n'
    items_json="$items_json      \"image\": \"$(json_escape "$image_path")\","$'\n'
    items_json="$items_json      \"name\": \"$(json_escape "$name")\","$'\n'
    if [ -n "$meta_name_en" ]; then
      items_json="$items_json      \"name_en\": \"$(json_escape "$meta_name_en")\","$'\n'
    fi
    if [[ "$meta_bundle" =~ ^[0-9]+$ ]] && [ "$((10#$meta_bundle))" -gt 0 ]; then
      items_json="$items_json      \"bundle\": $((10#$meta_bundle)),"$'\n'
      case "$(printf '%s' "$meta_bundle_unique" | tr '[:upper:]' '[:lower:]')" in
        yes|true|1|oui) items_json="$items_json      \"bundle_unique\": true,"$'\n' ;;
      esac
    fi
    case "$(printf '%s' "$meta_bundle_exclude" | tr '[:upper:]' '[:lower:]')" in
      yes|true|1|oui) items_json="$items_json      \"bundle_exclude\": true,"$'\n' ;;
    esac
    case "$(printf '%s' "$meta_unavailable" | tr '[:upper:]' '[:lower:]')" in
      yes|true|1|oui) items_json="$items_json      \"unavailable\": true,"$'\n' ;;
    esac
    items_json="$items_json      \"price\": $(format_price "$meta_price")"$'\n'
    items_json="$items_json    }"
    item_separator=","
  done

  if [ -z "$items_json" ]; then
    categories_json="$categories_json$category_separator"$'\n'"  \"$(json_escape "$category")\": []"
  else
    categories_json="$categories_json$category_separator"$'\n'"  \"$(json_escape "$category")\": [$items_json"$'\n'"  ]"
  fi
  category_separator=","
done

if [ -z "$categories_json" ]; then
  printf '{}\n' > "$OUTPUT_FILE.tmp"
else
  printf '{%s\n}\n' "$categories_json" > "$OUTPUT_FILE.tmp"
fi
mv "$OUTPUT_FILE.tmp" "$OUTPUT_FILE"
echo "Wrote $OUTPUT_FILE"
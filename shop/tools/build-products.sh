#!/usr/bin/env bash
# Builds products.json from the images and optional .txt files found in products/<category>/
# Meta file format (same base name as the image):
#   name=Bol en céramique
#   name_en=Ceramic bowl   (optional)
#   bundle=3               (optional, the customer picks 3 items of the same category)
#   bundle_unique=yes      (optional, with bundle: each item can be picked only once)
#   bundle_exclude=yes     (optional, this item cannot be picked inside a bundle)
#   unavailable=yes        (optional, the item is shown as no longer available)
#   price=24,50
#
# Only bash built-ins are used inside the loops: starting an external program
# (tr, sed, awk...) is very slow on Windows, so none is launched per product.

set -eu

if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "Error: bash 4 or newer is required (the bash shipped with Git for Windows is fine)" >&2
  exit 1
fi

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

# Results are returned through global variables: a $(...) would start a subshell
escaped=""
json_escape() {
  escaped="${1//\\/\\\\}"
  escaped="${escaped//\"/\\\"}"
}

is_yes() {
  case "${1,,}" in
    yes|true|1|oui) return 0 ;;
  esac
  return 1
}

# Sets price_json to a valid JSON number, or null when the price is missing or unreadable
price_json="null"
format_price() {
  local price="${1//,/.}"
  # Drop currency symbols, spaces and any other non-numeric characters
  price="${price//[^0-9.]/}"
  price_json="null"
  if [ -z "$price" ] || [ "$price" = "." ]; then
    return 0
  fi

  local whole="${price%%.*}"
  local fraction=""
  if [[ "$price" == *.* ]]; then
    fraction="${price#*.}"
    fraction="${fraction%%.*}"
  fi
  # Remove trailing zeros of the decimals, and leading zeros of the integer part
  fraction="${fraction%"${fraction##*[!0]}"}"
  price_json="$((10#${whole:-0}))"
  if [ -n "$fraction" ]; then
    price_json="$price_json.$fraction"
  fi
}

# Sets the meta_* variables from a key=value (or key: value) file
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
    # Tolerate a UTF-8 BOM (added by some Windows editors) at the start of the file
    line="${line#$'\xef\xbb\xbf'}"
    if [[ "$line" =~ $pattern ]]; then
      key="${BASH_REMATCH[1],,}"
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

categories_json=""
category_separator=""

for category_dir in "$PRODUCTS_DIR"/*/; do
  category="${category_dir%/}"
  category="${category##*/}"
  items_json=""
  item_separator=""

  for file in "$category_dir"*; do
    [ -f "$file" ] || continue
    lower_file="${file,,}"
    case "$lower_file" in
      *.jpg|*.jpeg|*.png|*.webp|*.gif|*.avif) ;;
      *) continue ;;
    esac

    file_name="${file##*/}"
    base_name="${file_name%.*}"
    meta_file="$category_dir$base_name.txt"
    read_meta "$meta_file"

    # Diagnostic mode: BUILD_PRODUCTS_DEBUG=1 bash tools/build-products.sh
    if [ "${BUILD_PRODUCTS_DEBUG:-0}" = "1" ]; then
      if [ -f "$meta_file" ]; then meta_status="found"; else meta_status="MISSING"; fi
      echo "[$meta_status] $file <- $meta_file | name='$meta_name' price='$meta_price' bundle='$meta_bundle'" >&2
    fi

    name="${meta_name:-$base_name}"
    item="    {"$'\n'
    json_escape "$PRODUCTS_DIR/$category/$file_name"
    item+="      \"image\": \"$escaped\","$'\n'
    json_escape "$name"
    item+="      \"name\": \"$escaped\","$'\n'
    if [ -n "$meta_name_en" ]; then
      json_escape "$meta_name_en"
      item+="      \"name_en\": \"$escaped\","$'\n'
    fi
    if [[ "$meta_bundle" =~ ^[0-9]+$ ]] && [ "$((10#$meta_bundle))" -gt 0 ]; then
      item+="      \"bundle\": $((10#$meta_bundle)),"$'\n'
      if is_yes "$meta_bundle_unique"; then item+="      \"bundle_unique\": true,"$'\n'; fi
    fi
    if is_yes "$meta_bundle_exclude"; then item+="      \"bundle_exclude\": true,"$'\n'; fi
    if is_yes "$meta_unavailable"; then item+="      \"unavailable\": true,"$'\n'; fi
    format_price "$meta_price"
    item+="      \"price\": $price_json"$'\n'
    item+="    }"

    items_json+="$item_separator"$'\n'"$item"
    item_separator=","
  done

  json_escape "$category"
  if [ -z "$items_json" ]; then
    categories_json+="$category_separator"$'\n'"  \"$escaped\": []"
  else
    categories_json+="$category_separator"$'\n'"  \"$escaped\": [$items_json"$'\n'"  ]"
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
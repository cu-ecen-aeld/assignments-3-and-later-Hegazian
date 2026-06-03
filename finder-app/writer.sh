#!/bin/sh
# Writer script for AESD assignment 1

# Check if both arguments are specified
if [ $# -lt 2 ]; then
    echo "Error: Missing required arguments."
    echo "Usage: $0 <writefile> <writestr>"
    exit 1
fi

writefile=$1
writestr=$2

# Extract the directory path from the full file path
dirpath=$(dirname "$writefile")

# Create the directory path if it doesn't exist
# mkdir -p will safely do nothing if the directory already exists
if ! mkdir -p "$dirpath" 2>/dev/null; then
    echo "Error: Could not create directory path $dirpath"
    exit 1
fi

# Write the string to the file, overwriting any existing content
if ! echo "$writestr" > "$writefile" 2>/dev/null; then
    echo "Error: File '$writefile' could not be created or written to."
    exit 1
fi

exit 0
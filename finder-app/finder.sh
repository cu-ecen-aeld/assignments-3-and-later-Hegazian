#!/bin/sh
# Finder script for AESD assignment 1

# Check if both arguments are specified
if [ $# -lt 2 ]; then
    echo "Error: Missing required arguments."
    echo "Usage: $0 <filesdir> <searchstr>"
    exit 1
fi

filesdir=$1
searchstr=$2

# Check if filesdir represents a directory on the filesystem
if [ ! -d "$filesdir" ]; then
    echo "Error: Directory '$filesdir' does not exist."
    exit 1
fi

# Count the total number of files in the directory and subdirectories
# -type f ensures we only count regular files
X=$(find "$filesdir" -type f | wc -l)

# Count the number of matching lines across all files
# grep -r searches recursively, -h suppresses filenames in the output
Y=$(grep -r "$searchstr" "$filesdir" 2>/dev/null | wc -l)

# Print the final result
echo "The number of files are $X and the number of matching lines are $Y"

exit 0
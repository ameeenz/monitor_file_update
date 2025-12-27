This script will monitor file behavior based on 3 main factors:
1- does file exist for today?
2- if it exists, does it have today time stamp?
3- if it exists, is file size below 2kb?
This 3 factors would use check_directory function.
There is a special check which would compare today file with yesterday file. you have to pass 3rd arguments to this function which is a filter name. in this case if file's name contains "part1" or "part2" or "third" will use this special check.

there is other func (check_directory_aggregate) which would count a specific file and calculate the sum of counted files.

other function called check_irregular_directory would only echo the last modified file.

-- One row per hour of the day (24 rows). Order time is a separate dimension from
-- the date so that the date dimension stays at one row per day.
-- In Milestone 2, query A1 needed four lines of EXTRACT conditions to find late-night
-- orders. is_late_night replaces that with one column (10 PM to 1:59 AM).

select
    hour_of_day                                              as time_key,
    hour_of_day,
    format_time('%I %p', time(hour_of_day, 0, 0))            as hour_label,
    case
        when hour_of_day between 0 and 4   then 'Late Night'
        when hour_of_day between 5 and 10  then 'Morning'
        when hour_of_day between 11 and 13 then 'Lunch'
        when hour_of_day between 14 and 16 then 'Afternoon'
        when hour_of_day between 17 and 20 then 'Dinner'
        else 'Evening'
    end                                                      as daypart,
    hour_of_day >= 22 or hour_of_day < 2                     as is_late_night,
    hour_of_day between 11 and 13
        or hour_of_day between 17 and 20                     as is_meal_peak
from unnest(generate_array(0, 23)) as hour_of_day

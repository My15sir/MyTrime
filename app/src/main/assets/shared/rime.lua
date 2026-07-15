-- SPDX-FileCopyrightText: 2026 MyTrime contributors
-- SPDX-License-Identifier: GPL-3.0-or-later

function current_date_time_filter(input)
  for candidate in input:iter() do
    yield(candidate)

    if candidate.text == "时间" then
      yield(Candidate("current_time", candidate.start, candidate._end,
        os.date("%H:%M:%S"), "当前时间"))
    elseif candidate.text == "日期" then
      yield(Candidate("current_date", candidate.start, candidate._end,
        os.date("%Y-%m-%d"), "当前日期"))
    end
  end
end

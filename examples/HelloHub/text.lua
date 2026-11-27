local Text = {}

function Text.repeated(word, times)
    local parts = {}
    for index = 1, times do parts[index] = word end
    return table.concat(parts, " ")
end

return Text

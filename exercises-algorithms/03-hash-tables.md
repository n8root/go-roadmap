# 03. Хеш-таблицы и множества

## Цель

Использовать `map` и идею хеширования для подсчёта частот, быстрого поиска complement-пары, группировки по ключу; понимать компромисс **время vs память** и случай коллизий на уровне модели.

---

## Задания

### Задание 1. Частотный словарь

Дана строка (или слайс рун). Выведи символы с количеством вхождений. Оценка: **O(n)** время, **O(алфавит)** память.

```go
package main

import "fmt"

// charFrequency считает частоту каждого символа в строке.
func charFrequency(s string) map[rune]int {
    freq := make(map[rune]int)
    for _, ch := range s { // range по строке итерирует по рунам (Unicode code points)
        freq[ch]++
    }
    return freq
}

// wordFrequency считает частоту слов (разделённых пробелами).
func wordFrequency(words []string) map[string]int {
    freq := make(map[string]int, len(words))
    for _, w := range words {
        freq[w]++
    }
    return freq
}

func main() {
    freq := charFrequency("hello")
    fmt.Println(freq)
    // map[e:1 h:1 l:2 o:1]

    // Порядок итерации по map в Go НЕ определён — каждый раз может быть разным!
    for ch, count := range freq {
        fmt.Printf("%c: %d\n", ch, count)
    }
}
```

> 💡 Подсказка: В Go `map` не гарантирует порядок итерации. Если нужен детерминированный вывод — соберите ключи в слайс и отсортируйте его перед выводом. Нулевое значение для `int` равно `0`, поэтому `freq[ch]++` корректно работает для новых ключей.

### Задание 2. Two Sum без сортировки

Дан массив целых и `target`. Найди два индекса (не обязательно различных, уточни в контракте), сумма значений равна `target`. Решение за **O(n)** в среднем с `map`.

1. Как обработать дубликаты, если нужны именно **индексы**?
2. Что меняется, если нужны **уникальные пары значений**?

```go
// twoSumIndices возвращает два индекса i, j (i < j), что a[i]+a[j] == target.
// Предполагается ровно одно решение. Возвращает (-1, -1) если нет.
func twoSumIndices(a []int, target int) (int, int) {
    // seen[value] = индекс первого вхождения
    seen := make(map[int]int, len(a))
    for j, v := range a {
        complement := target - v
        if i, ok := seen[complement]; ok {
            return i, j // нашли: a[i] + a[j] == target
        }
        seen[v] = j // запоминаем текущий элемент для будущих дополнений
    }
    return -1, -1
}

// twoSumPairs возвращает уникальные пары значений (не индексов).
func twoSumPairs(a []int, target int) [][2]int {
    freq := make(map[int]int)
    for _, v := range a {
        freq[v]++
    }
    var pairs [][2]int
    visited := make(map[int]bool)
    for _, v := range a {
        complement := target - v
        if freq[complement] > 0 && !visited[v] {
            // Избегаем дубликатов пар и случая v+v=target при freq[v]==1
            if complement != v || freq[v] >= 2 {
                pairs = append(pairs, [2]int{min(v, complement), max(v, complement)})
                visited[v] = true
                visited[complement] = true
            }
        }
    }
    return pairs
}

func main() {
    a := []int{2, 7, 11, 15}
    i, j := twoSumIndices(a, 9)
    fmt.Printf("indices: %d, %d\n", i, j) // indices: 0, 1

    b := []int{1, 5, 3, 3, 4}
    pairs := twoSumPairs(b, 6)
    fmt.Println(pairs) // [[1 5] [3 3]]
}
```

> 💡 Подсказка: Ключевая идея: вместо «ищу второй элемент пары» думай «проверяю, видел ли я дополнение (`target - v`) раньше». Это превращает O(n²) перебор пар в O(n) проход с хешем.

### Задание 3. Анаграммы

Сгруппируй строки, которые являются анаграммами друг друга (ключ — отсортированная строка или счётчик букв).

1. Сравни память и время для ключа «сортировка строки» vs «массив из 26 счётчиков» для латиницы.

```go
package main

import (
    "fmt"
    "sort"
)

// groupAnagramsSort использует отсортированную строку как ключ.
// Время: O(n · k log k), где n — количество строк, k — средняя длина строки.
// Память: O(n · k) для хранения групп.
func groupAnagramsSort(words []string) [][]string {
    groups := make(map[string][]string)
    for _, w := range words {
        runes := []rune(w)
        sort.Slice(runes, func(i, j int) bool { return runes[i] < runes[j] })
        key := string(runes)
        groups[key] = append(groups[key], w)
    }
    result := make([][]string, 0, len(groups))
    for _, g := range groups {
        result = append(result, g)
    }
    return result
}

// groupAnagramsCount использует счётчик букв как ключ (только латиница).
// Время: O(n · k), где k — длина строки (нет сортировки).
// Память: O(n · k) — аналогично.
func groupAnagramsCount(words []string) [][]string {
    groups := make(map[[26]int][]string)
    for _, w := range words {
        var count [26]int
        for _, ch := range w {
            count[ch-'a']++
        }
        groups[count] = append(groups[count], w)
    }
    result := make([][]string, 0, len(groups))
    for _, g := range groups {
        result = append(result, g)
    }
    return result
}

func main() {
    words := []string{"eat", "tea", "tan", "ate", "nat", "bat"}
    fmt.Println(groupAnagramsSort(words))
    // Примерный вывод: [[eat tea ate] [tan nat] [bat]]
}
```

**Сравнение подходов:**

| Подход | Время построения ключа | Применимость |
|--------|------------------------|--------------|
| Сортировка строки | O(k log k) | Любой алфавит (Unicode) |
| Массив счётчиков [26]int | O(k) | Только латиница (a-z) |
| Массив счётчиков [26]int как map-ключ | O(k) | Только латиница, быстрее |

> 💡 Подсказка: В Go массив фиксированного размера (`[26]int`) является сравнимым типом и может служить ключом в `map`. Это позволяет не конвертировать счётчик в строку, что экономит аллокации.

### Задание 4. Подотрезок с at most K различных

(По желанию, сложнее.) Дан массив целых. Найди длину **самого длинного** подотрезка, в котором **не более K** различных значений. Подсказка: `map` частот + скользящее окно.

```go
// longestSubarrayKDistinct возвращает длину самого длинного подотрезка
// с не более чем k различными значениями.
func longestSubarrayKDistinct(a []int, k int) int {
    freq := make(map[int]int) // частота каждого элемента в текущем окне
    l, best := 0, 0

    for r := 0; r < len(a); r++ {
        freq[a[r]]++ // добавляем элемент в окно

        // Пока в окне более k различных значений — сужаем слева
        for len(freq) > k {
            freq[a[l]]--
            if freq[a[l]] == 0 {
                delete(freq, a[l]) // убираем из map, когда частота = 0
            }
            l++
        }

        if r-l+1 > best {
            best = r - l + 1
        }
    }
    return best
}

// Ожидаемый вывод:
// longestSubarrayKDistinct([]int{1,2,1,2,3}, 2) = 4  → [1,2,1,2]
// longestSubarrayKDistinct([]int{1,2,1,3,4}, 3) = 4  → [2,1,3,4]
```

> 💡 Подсказка: `len(map)` в Go — O(1) операция, она возвращает количество ключей. Поэтому проверка `len(freq) > k` даёт количество **различных** значений в текущем окне.

### Задание 5. Концептуально

1. Почему в худшем случае операции с `map` в Go не гарантируют O(1) на уровне формальной модели?
2. Когда предпочтительнее отсортировать и работать с двумя указателями вместо `map`?

**Пояснение к вопросу 1:**  
`map` в Go реализован как хеш-таблица. Коллизии обрабатываются цепочками (связные списки в бакетах). В худшем случае, если все ключи попадают в один бакет (подобранные «злым» входом), поиск деградирует до O(n). Go использует случайное семя хеш-функции при старте программы для защиты от атак. На практике операции амортизированно O(1).

**Пояснение к вопросу 2:**  
Два указателя предпочтительнее когда:
- Нужна **O(1) доп. память** (хеш требует O(n))
- Данные уже отсортированы
- Нужна **детерминированность** (хеш-порядок не определён)
- Работаем с числами и важна **кэш-локальность**

```go
// Сравнение: поиск пары с суммой target
// Вариант с map: O(n) время, O(n) память
// Вариант с сортировкой + два указателя: O(n log n) время, O(1) доп. память

// Если массив уже отсортирован → два указателя явно лучше!
// Если нужно много раз проверять разные target → map быстрее после O(n) построения
```

---

## Полезные ссылки

- [Go maps in action — The Go Blog](https://go.dev/blog/maps) — официальная документация по map в Go
- [LeetCode — Hash Table tag](https://leetcode.com/tag/hash-table/) — задачи на хеш-таблицы
- [Hash Table — Wikipedia](https://en.wikipedia.org/wiki/Hash_table) — теория хеш-таблиц
- [Go map internals — Dave Cheney](https://dave.cheney.net/2018/05/29/how-the-go-runtime-implements-maps-efficiently-without-generics) — внутреннее устройство map в Go
- [NeetCode — Two Sum explanation](https://www.youtube.com/watch?v=KLlXCFG5TnA) — разбор задачи Two Sum

---

## Чекпоинты готовности

- [ ] Решаю Two Sum и группировку анаграмм с хешем без подглядывания
- [ ] Понимаю роль компромисса память/время
- [ ] Могу сформулировать контракт функции (дубликаты индексов, устойчивость)

# 04. Бинарный поиск и сортировки

## Цель

Уверенно писать **бинарный поиск** без off-by-one, понимать `sort.Slice` / `sort.Search`, знать типичные сортировки и их свойства (стабильность, in-place).

---

## Задания

### Задание 1. Классический бинарный поиск

Отсортированный слайс **по возрастанию**, цель `x`. Верни индекс `x` или -1. Реализуй цикл с инвариантами `left`, `right` (выбери полуинтервал `[left, right)` или `[left, right]` и придерживайся одного стиля).

```go
// binarySearch ищет x в отсортированном срезе a.
// Инвариант: если x есть в a, то a[left] <= x <= a[right].
// Используем закрытый интервал [left, right].
func binarySearch(a []int, x int) int {
    left, right := 0, len(a)-1
    for left <= right {
        // Используем left + (right-left)/2 вместо (left+right)/2
        // чтобы избежать переполнения при больших индексах
        mid := left + (right-left)/2
        switch {
        case a[mid] == x:
            return mid
        case a[mid] < x:
            left = mid + 1 // x правее: отсекаем левую половину включая mid
        default:
            right = mid - 1 // x левее: отсекаем правую половину включая mid
        }
    }
    return -1
}

// Вариант с полуоткрытым интервалом [left, right)
// Инвариант: ответ находится в [left, right)
func binarySearchHalfOpen(a []int, x int) int {
    left, right := 0, len(a) // right = len(a), не len(a)-1!
    for left < right {       // строго <, не <=
        mid := left + (right-left)/2
        if a[mid] == x {
            return mid
        } else if a[mid] < x {
            left = mid + 1
        } else {
            right = mid // mid не включаем в следующую итерацию
        }
    }
    return -1
}

// Ожидаемый вывод:
// binarySearch([]int{1,3,5,7,9}, 7) = 3
// binarySearch([]int{1,3,5,7,9}, 4) = -1
```

> 💡 Подсказка: Самая частая ошибка — off-by-one на границах. Выберите **один** стиль интервала и используйте его везде. Стиль `[left, right)` особенно удобен: завершение при `left == right`, и оба указателя сходятся в одну точку без `±1` рассуждений.

### Задание 2. Lower bound / upper bound

1. Первый индекс `i`, где `a[i] >= x`.
2. Первый индекс `i`, где `a[i] > x`.

Свяжи это с `sort.Search` в стандартной библиотеке Go.

```go
import "sort"

// lowerBound возвращает первый индекс i, где a[i] >= x.
// Если все элементы < x, возвращает len(a).
func lowerBound(a []int, x int) int {
    left, right := 0, len(a)
    for left < right {
        mid := left + (right-left)/2
        if a[mid] < x {
            left = mid + 1
        } else {
            right = mid
        }
    }
    return left
}

// upperBound возвращает первый индекс i, где a[i] > x.
// Если все элементы <= x, возвращает len(a).
func upperBound(a []int, x int) int {
    left, right := 0, len(a)
    for left < right {
        mid := left + (right-left)/2
        if a[mid] <= x {
            left = mid + 1
        } else {
            right = mid
        }
    }
    return left
}

// То же самое через sort.Search:
// sort.Search(n, f) возвращает наименьший i в [0, n),
// при котором f(i) == true. f должна быть монотонной: false, false, ..., true, true.
func lowerBoundStd(a []int, x int) int {
    return sort.Search(len(a), func(i int) bool { return a[i] >= x })
}

func upperBoundStd(a []int, x int) int {
    return sort.Search(len(a), func(i int) bool { return a[i] > x })
}

func main() {
    a := []int{1, 3, 3, 5, 7, 9}
    fmt.Println(lowerBound(a, 3))    // 1 — первый индекс с a[i] >= 3
    fmt.Println(upperBound(a, 3))    // 3 — первый индекс с a[i] > 3
    // Количество вхождений 3: upperBound - lowerBound = 3 - 1 = 2
}
```

> 💡 Подсказка: `sort.Search` — это обобщённый бинарный поиск для любого монотонного предиката. Через него можно находить lower/upper bound, корень уравнения, минимальное k при котором что-то выполнимо. Важно: предикат должен быть монотонным (false...false...true...true).

### Задание 3. Квадратный корень целочисленно

Найди \(\lfloor \sqrt{n} \rfloor\) для `n >= 0` через бинарный поиск за **O(log n)**.

```go
// mySqrt возвращает floor(sqrt(n)) через бинарный поиск.
func mySqrt(n int) int {
    if n == 0 {
        return 0
    }
    // Ищем наибольший x такой, что x*x <= n
    // sort.Search ищет наименьший x, при котором x*x > n
    // Вычитаем 1 из результата
    result := sort.Search(n, func(x int) bool {
        return x*x > n
    })
    return result - 1
}

// Вариант с явным бинарным поиском:
func mySqrtManual(n int) int {
    if n == 0 {
        return 0
    }
    left, right := 1, n
    for left < right {
        mid := left + (right-left+1)/2 // округляем вверх, чтобы избежать зависания
        if mid <= n/mid {              // mid*mid <= n, но без риска переполнения
            left = mid
        } else {
            right = mid - 1
        }
    }
    return left
}

// Ожидаемый вывод:
// mySqrt(8) = 2  (√8 ≈ 2.83, floor = 2)
// mySqrt(9) = 3
// mySqrt(0) = 0
```

> 💡 Подсказка: При вычислении `mid*mid` может произойти переполнение `int` для больших n. Используйте `mid <= n/mid` вместо `mid*mid <= n` — это арифметически эквивалентно (при положительных числах), но безопасно.

### Задание 4. Поворот массива

Сдвинь слайс циклически на `k` позиций вправо за **O(n)** времени и **O(1)** доп. памяти (или обоснуй другой подход).

```go
// rotate сдвигает слайс a вправо на k позиций.
// Трёхкратный разворот: reversal trick — O(n) время, O(1) память.
func rotate(a []int, k int) {
    n := len(a)
    k = k % n // обработка k >= n
    reverse(a, 0, n-1)   // разворачиваем весь массив
    reverse(a, 0, k-1)   // разворачиваем первые k элементов
    reverse(a, k, n-1)   // разворачиваем оставшиеся
}

func reverse(a []int, l, r int) {
    for l < r {
        a[l], a[r] = a[r], a[l]
        l++
        r--
    }
}

// Ожидаемый вывод:
// a = [1,2,3,4,5,6,7], k = 3
// После rotate: [5,6,7,1,2,3,4]
//
// Шаги:
// 1. reverse(0,6): [7,6,5,4,3,2,1]
// 2. reverse(0,2): [5,6,7,4,3,2,1]
// 3. reverse(3,6): [5,6,7,1,2,3,4] ✓
```

> 💡 Подсказка: Трюк «три разворота» — классический приём для in-place ротации. Запомните порядок: сначала весь массив, потом первые k, потом оставшиеся. Не забудьте `k = k % n` для обработки больших значений k.

### Задание 5. Сортировки «на бумаге»

Для массива из 6–8 чисел покажи шаги:

1. Insertion sort.
2. Merge sort (разбиение до одиночек и слияние).

Укажи худший случай по времени для каждой.

```go
// Insertion sort — O(n²) худший случай, O(n) лучший (почти отсортированный)
// Стабильная, in-place, хорошо работает на малых n и почти отсортированных данных
func insertionSort(a []int) {
    for i := 1; i < len(a); i++ {
        key := a[i]
        j := i - 1
        // Сдвигаем элементы, большие key, вправо
        for j >= 0 && a[j] > key {
            a[j+1] = a[j]
            j--
        }
        a[j+1] = key
    }
}

// Merge sort — O(n log n) всегда, O(n) доп. памяти
// Стабильная, НЕ in-place (без сложных трюков)
func mergeSort(a []int) []int {
    if len(a) <= 1 {
        return a
    }
    mid := len(a) / 2
    left := mergeSort(a[:mid])
    right := mergeSort(a[mid:])
    return merge(left, right)
}

func merge(left, right []int) []int {
    result := make([]int, 0, len(left)+len(right))
    i, j := 0, 0
    for i < len(left) && j < len(right) {
        if left[i] <= right[j] { // <= обеспечивает стабильность
            result = append(result, left[i])
            i++
        } else {
            result = append(result, right[j])
            j++
        }
    }
    result = append(result, left[i:]...)
    result = append(result, right[j:]...)
    return result
}

// Пример на бумаге для [5, 2, 8, 1, 9, 3]:
// Insertion sort:
// i=1: key=2, [2, 5, 8, 1, 9, 3]
// i=2: key=8, [2, 5, 8, 1, 9, 3] (без изменений)
// i=3: key=1, [1, 2, 5, 8, 9, 3]
// i=4: key=9, [1, 2, 5, 8, 9, 3] (без изменений)
// i=5: key=3, [1, 2, 3, 5, 8, 9]
```

### Задание 6. Стабильность

Почему стабильная сортировка важна, если сортируешь записи сначала по одному ключу, потом по другому? Пример из практики (логи, UI).

**Сравнительная таблица алгоритмов сортировки:**

| Алгоритм | Время (avg) | Время (worst) | Память | Стабильна | In-place |
|----------|-------------|---------------|--------|-----------|----------|
| Insertion sort | O(n²) | O(n²) | O(1) | Да | Да |
| Merge sort | O(n log n) | O(n log n) | O(n) | Да | Нет |
| Quick sort | O(n log n) | O(n²) | O(log n) | Нет | Да |
| Heap sort | O(n log n) | O(n log n) | O(1) | Нет | Да |
| Timsort (Go) | O(n log n) | O(n log n) | O(n) | Да | Нет |

> 💡 Подсказка: В Go `sort.Slice` **нестабилен** (использует pdqsort). Для стабильной сортировки используйте `sort.SliceStable`. Пример: сортируем логи сначала по уровню, потом по времени — без стабильности порядок записей одного уровня будет случайным.

```go
import "sort"

type LogEntry struct {
    Level string
    Time  int
    Msg   string
}

logs := []LogEntry{
    {"ERROR", 3, "db fail"},
    {"INFO",  1, "start"},
    {"ERROR", 1, "timeout"},
    {"INFO",  2, "ping"},
}

// Шаг 1: сортируем по Time (стабильно!)
sort.SliceStable(logs, func(i, j int) bool {
    return logs[i].Time < logs[j].Time
})
// Шаг 2: сортируем по Level (стабильно сохраняет порядок внутри уровня)
sort.SliceStable(logs, func(i, j int) bool {
    return logs[i].Level < logs[j].Level
})
// Результат: ERROR(1), ERROR(3), INFO(1), INFO(2)
// Внутри каждого уровня — по возрастанию Time ✓
```

---

## Полезные ссылки

- [sort package — pkg.go.dev](https://pkg.go.dev/sort) — документация sort.Search, sort.Slice, sort.SliceStable
- [Binary Search — Визуализация](https://visualgo.net/en/bst) — анимация бинарного поиска
- [Sorting Algorithms Animated](https://visualgo.net/en/sorting) — сравнение сортировок в анимации
- [Pattern-Defeating Quicksort](https://arxiv.org/abs/2106.05123) — алгоритм, используемый в Go
- [LeetCode — Binary Search tag](https://leetcode.com/tag/binary-search/) — задачи для тренировки

---

## Чекпоинты готовности

- [ ] Пишу бинпоиск без типичных off-by-one после пары попыток
- [ ] Использую `sort.Search` для монотонного предиката
- [ ] Называю асимптотику merge/quick/heapsort и знаю, какая стабильна из коробки в Go

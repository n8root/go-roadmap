# 07. Куча и приоритетная очередь

## Цель

Понимать **бинарную кучу** (min/max), операции `push`, `pop`, `peek`; применять `container/heap` в Go для **top-K** и слияния отсортированных последовательностей.

---

## Задания

### Задание 1. Ручная просейка

На бумаге: массив, представляющий min-heap, выполни `Pop` минимума и опиши шаги просейки вниз.

**Представление кучи массивом:**

```
Индексация (0-based):
- Родитель узла i:     (i-1) / 2
- Левый ребёнок i:     2*i + 1
- Правый ребёнок i:    2*i + 2

Min-heap: родитель ≤ обоих детей (для max-heap: ≥)

Пример min-heap: [1, 3, 6, 5, 9, 8]
Визуально:
        1
       / \
      3   6
     / \ /
    5  9 8
```

**Шаги операции Pop (извлечение минимума):**

```
1. Запомнить минимум: min = heap[0] = 1
2. Переместить последний элемент на вершину: heap[0] = heap[5] = 8
   heap = [8, 3, 6, 5, 9]  (длина уменьшилась)
3. Просейка вниз (sift-down) от индекса 0:
   - Узел 8, дети: left=3 (idx 1), right=6 (idx 2)
   - Минимальный ребёнок: 3 (idx 1) < 8 → меняем местами
   heap = [3, 8, 6, 5, 9]
   - Узел 8 (теперь idx 1), дети: left=5 (idx 3), right=9 (idx 4)
   - Минимальный ребёнок: 5 (idx 3) < 8 → меняем местами
   heap = [3, 5, 6, 8, 9]
   - Узел 8 (теперь idx 3), детей нет → стоп
4. Возвращаем min = 1
```

> 💡 Подсказка: Инвариант кучи — каждый узел не больше (для min-heap) своих детей. При sift-down всегда обменивайтесь с **меньшим** из детей, иначе вы нарушите инвариант для оставшегося ребёнка.

### Задание 2. Реализация через `container/heap`

Реализуй тип `IntHeap` по документации пакета `heap` (интерфейс `heap.Interface`). Добавь методы для push/pop и проверь на тестах.

```go
package main

import (
    "container/heap"
    "fmt"
)

// IntMinHeap — min-heap целых чисел.
// Реализует интерфейс heap.Interface:
//   Len() int
//   Less(i, j int) bool
//   Swap(i, j int)
//   Push(x any)
//   Pop() any
type IntMinHeap []int

func (h IntMinHeap) Len() int           { return len(h) }
func (h IntMinHeap) Less(i, j int) bool { return h[i] < h[j] } // min-heap
func (h IntMinHeap) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }

func (h *IntMinHeap) Push(x any) {
    *h = append(*h, x.(int))
}

func (h *IntMinHeap) Pop() any {
    old := *h
    n := len(old)
    val := old[n-1]    // последний элемент (минимум уже перемещён туда пакетом heap)
    *h = old[:n-1]
    return val
}

func main() {
    h := &IntMinHeap{5, 3, 8, 1, 4}
    heap.Init(h) // O(n) — построение кучи из произвольного массива

    heap.Push(h, 2) // O(log n)

    fmt.Println("Минимум:", (*h)[0]) // 1

    for h.Len() > 0 {
        fmt.Printf("%d ", heap.Pop(h)) // O(log n) каждый раз
    }
    // Вывод: 1 2 3 4 5 8
}

// IntMaxHeap — max-heap (только меняем Less).
type IntMaxHeap []int

func (h IntMaxHeap) Len() int           { return len(h) }
func (h IntMaxHeap) Less(i, j int) bool { return h[i] > h[j] } // max-heap: инвертируем
func (h IntMaxHeap) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }
func (h *IntMaxHeap) Push(x any)        { *h = append(*h, x.(int)) }
func (h *IntMaxHeap) Pop() any {
    old := *h
    val := old[len(old)-1]
    *h = old[:len(old)-1]
    return val
}
```

> 💡 Подсказка: `heap.Interface` в Go требует реализовать 5 методов. Главное — `Less(i, j)` определяет **порядок**: возвращайте `h[i] < h[j]` для min-heap и `h[i] > h[j]` для max-heap. `Push` и `Pop` работают с концом слайса — пакет `heap` сам выполняет просейку.

### Задание 3. Top-K

Дан массив целых и число `k`. Верни **k** наибольших элементов (в любом порядке). Решения:

1. Через сортировку всего массива — оценка.
2. Через min-heap размера k — оценка.

Когда какой вариант предпочтительнее?

```go
import (
    "container/heap"
    "sort"
)

// topKSort — сортировка всего массива. O(n log n) время, O(1) доп. памяти.
func topKSort(nums []int, k int) []int {
    sort.Sort(sort.Reverse(sort.IntSlice(nums)))
    return nums[:k]
}

// topKHeap — min-heap размера k. O(n log k) время, O(k) доп. память.
// Эффективнее при k << n (например, top-10 из миллиона).
func topKHeap(nums []int, k int) []int {
    h := &IntMinHeap{}
    heap.Init(h)

    for _, v := range nums {
        heap.Push(h, v)
        if h.Len() > k {
            heap.Pop(h) // удаляем минимум — оставляем только k наибольших
        }
    }
    return []int(*h) // оставшиеся k элементов — наибольшие (не отсортированные)
}

// Ожидаемый вывод:
// topKHeap([3,2,1,5,6,4], 2) = [5, 6] (или [6, 5] — порядок не гарантирован)
// topKHeap([3,2,3,1,2,4,5,5,6], 4) = [4, 5, 5, 6] (или любой порядок)
```

**Сравнение подходов:**

| Подход | Время | Память | Когда использовать |
|--------|-------|--------|-------------------|
| Полная сортировка | O(n log n) | O(1) | k близко к n |
| Min-heap размера k | O(n log k) | O(k) | k << n (top-10 из миллиона) |
| QuickSelect | O(n) среднее | O(1) | Только нужна граница, не порядок |

> 💡 Подсказка: Min-heap для top-K работает так: держим «корзину» из k лучших кандидатов. Новый элемент добавляем, если он больше текущего минимума корзины — и удаляем старый минимум. После прохода все k элементов корзины и есть top-K.

### Задание 4. Merge K sorted lists

Даны k отсортированных слайсов возрастающих чисел. Слей в один отсортированный слайс. Оптимально: **O(n log k)** где n — суммарное число элементов (куча по головам списков).

```go
// listItem представляет элемент в очереди слияния.
type listItem struct {
    val      int
    listIdx  int // из какого списка
    elemIdx  int // индекс в этом списке
}

// ListItemHeap — min-heap по значению.
type ListItemHeap []listItem

func (h ListItemHeap) Len() int           { return len(h) }
func (h ListItemHeap) Less(i, j int) bool { return h[i].val < h[j].val }
func (h ListItemHeap) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }
func (h *ListItemHeap) Push(x any)        { *h = append(*h, x.(listItem)) }
func (h *ListItemHeap) Pop() any {
    old := *h
    item := old[len(old)-1]
    *h = old[:len(old)-1]
    return item
}

// mergeKSorted сливает k отсортированных слайсов за O(n log k).
func mergeKSorted(lists [][]int) []int {
    h := &ListItemHeap{}
    heap.Init(h)

    // Инициализируем кучу первыми элементами каждого списка
    for i, list := range lists {
        if len(list) > 0 {
            heap.Push(h, listItem{list[0], i, 0})
        }
    }

    result := []int{}
    for h.Len() > 0 {
        item := heap.Pop(h).(listItem)
        result = append(result, item.val)

        // Добавляем следующий элемент из того же списка
        next := item.elemIdx + 1
        if next < len(lists[item.listIdx]) {
            heap.Push(h, listItem{
                val:     lists[item.listIdx][next],
                listIdx: item.listIdx,
                elemIdx: next,
            })
        }
    }
    return result
}

// Ожидаемый вывод:
// mergeKSorted([[1,4,5],[1,3,4],[2,6]]) = [1,1,2,3,4,4,5,6]
```

> 💡 Подсказка: Куча всегда содержит ровно k элементов (по одному «голове» от каждого списка). Каждый из n элементов ровно один раз попадает в кучу и выходит из неё — стоимость операции O(log k). Итого O(n log k).

### Задание 5. Медиана потока (опционально)

Поток чисел; после каждого вставления выведи медиану. Подсказка: две кучи (max слева, min справа) или усложнённый вариант.

```go
// MedianFinder поддерживает медиану потока через две кучи.
// lower (max-heap): меньшая половина элементов
// upper (min-heap): большая половина элементов
// Инвариант: len(lower) == len(upper) или len(lower) == len(upper)+1
type MedianFinder struct {
    lower IntMaxHeap // max-heap для левой (меньшей) половины
    upper IntMinHeap // min-heap для правой (большей) половины
}

func NewMedianFinder() *MedianFinder {
    mf := &MedianFinder{}
    heap.Init(&mf.lower)
    heap.Init(&mf.upper)
    return mf
}

func (mf *MedianFinder) AddNum(num int) {
    // Всегда добавляем сначала в lower
    heap.Push(&mf.lower, num)

    // Балансируем: максимум lower должен быть <= минимума upper
    if mf.upper.Len() > 0 && mf.lower[0] > mf.upper[0] {
        heap.Push(&mf.upper, heap.Pop(&mf.lower))
    }

    // Балансируем размеры: lower может быть больше upper максимум на 1
    if mf.lower.Len() > mf.upper.Len()+1 {
        heap.Push(&mf.upper, heap.Pop(&mf.lower))
    } else if mf.upper.Len() > mf.lower.Len() {
        heap.Push(&mf.lower, heap.Pop(&mf.upper))
    }
}

func (mf *MedianFinder) FindMedian() float64 {
    if mf.lower.Len() > mf.upper.Len() {
        return float64(mf.lower[0]) // нечётное количество элементов
    }
    return float64(mf.lower[0]+mf.upper[0]) / 2.0 // чётное
}
```

---

## Полезные ссылки

- [container/heap — pkg.go.dev](https://pkg.go.dev/container/heap) — официальная документация с примерами
- [Binary Heap — Visualgo](https://visualgo.net/en/heap) — анимация операций с кучей
- [Heap Data Structure — GeeksforGeeks](https://www.geeksforgeeks.org/heap-data-structure/) — теория и примеры
- [LeetCode — Heap tag](https://leetcode.com/tag/heap-priority-queue/) — задачи на приоритетную очередь
- [Top K Frequent Elements — NeetCode](https://www.youtube.com/watch?v=YPTqKIgVk-k) — разбор задачи top-K

---

## Чекпоинты готовности

- [ ] Объясняю инвариант кучи и индексацию детей: `2i+1`, `2i+2`
- [ ] Реализую top-K и merge k lists с оценкой сложности
- [ ] Умею использовать `container/heap` в Go

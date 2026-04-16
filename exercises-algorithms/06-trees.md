# 06. Деревья

## Цель

Реализовать и обходить **бинарное дерево** (pre/in/post-order, level-order), понимать свойства **BST**, решать базовые задачи на высоту, симметрию, путь.

---

## Задания

### Задание 1. Представление

Опиши структуру узла `TreeNode` с `Val`, `Left`, `Right`. Реализуй:

1. Pre-order, in-order, post-order (рекурсия и итерация со стеком — хотя бы один итеративный вариант).
2. Обход в ширину (очередь).

```go
// TreeNode — базовая структура узла бинарного дерева.
type TreeNode struct {
    Val   int
    Left  *TreeNode
    Right *TreeNode
}

// Вспомогательная функция для создания узла.
func newNode(val int) *TreeNode {
    return &TreeNode{Val: val}
}

// ============ Рекурсивные обходы ============

// PreOrder: корень → левое поддерево → правое поддерево
func preOrder(root *TreeNode, result *[]int) {
    if root == nil {
        return
    }
    *result = append(*result, root.Val) // посещаем корень первым
    preOrder(root.Left, result)
    preOrder(root.Right, result)
}

// InOrder: левое → корень → правое (для BST даёт отсортированный порядок!)
func inOrder(root *TreeNode, result *[]int) {
    if root == nil {
        return
    }
    inOrder(root.Left, result)
    *result = append(*result, root.Val)
    inOrder(root.Right, result)
}

// PostOrder: левое → правое → корень (удаление дерева, вычисление размера)
func postOrder(root *TreeNode, result *[]int) {
    if root == nil {
        return
    }
    postOrder(root.Left, result)
    postOrder(root.Right, result)
    *result = append(*result, root.Val)
}

// ============ Итеративный Pre-Order ============
// Итеративный обход важен при больших деревьях (избегает переполнения стека)

func preOrderIterative(root *TreeNode) []int {
    if root == nil {
        return nil
    }
    result := []int{}
    stack := []*TreeNode{root}

    for len(stack) > 0 {
        node := stack[len(stack)-1]
        stack = stack[:len(stack)-1] // pop

        result = append(result, node.Val)

        // Сначала кладём правый (чтобы левый был сверху и обработался первым)
        if node.Right != nil {
            stack = append(stack, node.Right)
        }
        if node.Left != nil {
            stack = append(stack, node.Left)
        }
    }
    return result
}

// ============ Итеративный In-Order ============

func inOrderIterative(root *TreeNode) []int {
    result := []int{}
    stack := []*TreeNode{}
    curr := root

    for curr != nil || len(stack) > 0 {
        // Идём как можно левее
        for curr != nil {
            stack = append(stack, curr)
            curr = curr.Left
        }
        // Достигли листа — возвращаемся
        curr = stack[len(stack)-1]
        stack = stack[:len(stack)-1]

        result = append(result, curr.Val)
        curr = curr.Right // идём в правое поддерево
    }
    return result
}

// ============ BFS (Level-Order) ============

func levelOrderTraversal(root *TreeNode) [][]int {
    if root == nil {
        return nil
    }
    result := [][]int{}
    queue := []*TreeNode{root}

    for len(queue) > 0 {
        levelSize := len(queue)
        level := make([]int, 0, levelSize)
        for i := 0; i < levelSize; i++ {
            node := queue[0]
            queue = queue[1:]
            level = append(level, node.Val)
            if node.Left != nil {
                queue = append(queue, node.Left)
            }
            if node.Right != nil {
                queue = append(queue, node.Right)
            }
        }
        result = append(result, level)
    }
    return result
}

// Пример дерева для тестирования:
//        1
//       / \
//      2   3
//     / \
//    4   5
//
// Pre-order:  [1, 2, 4, 5, 3]
// In-order:   [4, 2, 5, 1, 3]
// Post-order: [4, 5, 2, 3, 1]
// Level-order: [[1], [2, 3], [4, 5]]
```

> 💡 Подсказка: Запомните мнемонику: **Pre** = корень **Pre**жде дочерних, **In** = корень между дочерними, **Post** = корень после дочерних. In-order для BST даёт отсортированный порядок — это ключевое свойство!

### Задание 2. Поиск в BST

В BST найди значение `x`. Оценка **O(h)**.

```go
// searchBST ищет узел со значением x в BST.
// Использует свойство BST: left.Val < Val < right.Val.
// Сложность: O(h), где h — высота дерева.
// h = O(log n) для сбалансированного, O(n) для вырожденного (цепочки).
func searchBST(root *TreeNode, x int) *TreeNode {
    for root != nil {
        switch {
        case x == root.Val:
            return root
        case x < root.Val:
            root = root.Left  // x меньше — ищем в левом поддереве
        default:
            root = root.Right // x больше — ищем в правом поддереве
        }
    }
    return nil // не найдено
}

// insertBST вставляет значение в BST (для понимания структуры).
func insertBST(root *TreeNode, val int) *TreeNode {
    if root == nil {
        return newNode(val)
    }
    if val < root.Val {
        root.Left = insertBST(root.Left, val)
    } else if val > root.Val {
        root.Right = insertBST(root.Right, val)
    }
    return root
}
```

> 💡 Подсказка: Поиск в BST — по сути бинарный поиск на дереве. Ключевое свойство: левое поддерево содержит только значения **меньше** текущего, правое — только **больше**. Для вырожденного BST (вставляли в отсортированном порядке) высота h = n-1, что даёт O(n) поиск.

### Задание 3. Высота и сбалансированность

1. Высота дерева (число рёбер или узлов — зафиксируй в контракте).
2. Проверка: сбалансировано ли дерево (разница высот левого и правого поддерева не более 1 для каждого узла) за **O(n)**.

```go
// height возвращает высоту дерева в рёбрах (-1 для nil, 0 для листа).
func height(root *TreeNode) int {
    if root == nil {
        return -1 // соглашение: пустое дерево имеет высоту -1
    }
    leftH := height(root.Left)
    rightH := height(root.Right)
    if leftH > rightH {
        return leftH + 1
    }
    return rightH + 1
}

// isBalanced проверяет сбалансированность за O(n).
// Идея: совместить вычисление высоты с проверкой.
// Возвращаем -2 как сигнал «несбалансировано» (sentinel value).
func isBalanced(root *TreeNode) bool {
    return checkHeight(root) != -2
}

func checkHeight(root *TreeNode) int {
    if root == nil {
        return -1
    }
    leftH := checkHeight(root.Left)
    if leftH == -2 {
        return -2 // ранний выход
    }
    rightH := checkHeight(root.Right)
    if rightH == -2 {
        return -2 // ранний выход
    }

    diff := leftH - rightH
    if diff < -1 || diff > 1 {
        return -2 // несбалансировано
    }
    if leftH > rightH {
        return leftH + 1
    }
    return rightH + 1
}

// Антипример (O(n²) — наивный подход):
// func isBalancedSlow(root *TreeNode) bool {
//     if root == nil { return true }
//     lh, rh := height(root.Left), height(root.Right)  // O(n) каждый вызов
//     diff := lh - rh
//     return diff >= -1 && diff <= 1 &&
//         isBalancedSlow(root.Left) && isBalancedSlow(root.Right)
//     // Итого O(n²) из-за повторного вычисления высот
// }
```

> 💡 Подсказка: Классическая ошибка — вызывать `height()` внутри `isBalanced()`. Это даёт O(n²), потому что height пересчитывается для каждого поддерева заново. Решение: вернуть высоту и признак несбалансированности **одновременно** через sentinel-значение.

### Задание 4. Симметричное дерево

Проверь, зеркально ли левое и правое поддерево.

```go
// isSymmetric проверяет, является ли дерево зеркально симметричным.
func isSymmetric(root *TreeNode) bool {
    if root == nil {
        return true
    }
    return isMirror(root.Left, root.Right)
}

// isMirror проверяет, являются ли два дерева зеркальным отражением друг друга.
func isMirror(left, right *TreeNode) bool {
    if left == nil && right == nil {
        return true
    }
    if left == nil || right == nil {
        return false // одно nil, другое нет
    }
    return left.Val == right.Val &&
        isMirror(left.Left, right.Right) && // внешние поддеревья
        isMirror(left.Right, right.Left)    // внутренние поддеревья
}

// Ожидаемый вывод:
//     1          1
//    / \        / \
//   2   2      2   2
//  / \ / \    /     \
// 3  4 4  3  3       3
// isSymmetric = true (левый пример)
// isSymmetric = false (правый пример — 4 отсутствует с обеих сторон несимметрично)
```

### Задание 5. LCA в BST

Наименьший общий предок двух значений в **BST** — за **O(h)** без хранения полного пути (идём от корня).

```go
// lcaBST находит наименьшего общего предка p и q в BST.
// Использует свойство BST: если оба значения < root → LCA в левом поддереве,
// если оба > root → в правом, иначе root и есть LCA.
func lcaBST(root *TreeNode, p, q int) *TreeNode {
    for root != nil {
        if p < root.Val && q < root.Val {
            root = root.Left // оба слева
        } else if p > root.Val && q > root.Val {
            root = root.Right // оба справа
        } else {
            return root // root — это LCA (они по разные стороны или один из них = root.Val)
        }
    }
    return nil
}

// lcaGeneral — LCA для обычного (не BST) бинарного дерева.
// Сложность O(n) — обходим всё дерево.
func lcaGeneral(root *TreeNode, p, q int) *TreeNode {
    if root == nil || root.Val == p || root.Val == q {
        return root
    }
    left := lcaGeneral(root.Left, p, q)
    right := lcaGeneral(root.Right, p, q)

    if left != nil && right != nil {
        return root // p и q по разные стороны
    }
    if left != nil {
        return left
    }
    return right
}
```

> 💡 Подсказка: В BST LCA находится за O(h) итеративно — не нужно хранить путь или делать два прохода. В обычном дереве нужен O(n) алгоритм с постфиксным обходом. Умение объяснить эту разницу — хороший знак на собеседовании.

### Задание 6. Путь суммы

Есть ли путь от корня до **листа**, сумма значений равна `target`? Все числа могут быть любыми — обсуди, нужны ли отрицательные для уникальности ответа.

```go
// hasPathSum проверяет, существует ли путь от корня до листа с суммой = target.
func hasPathSum(root *TreeNode, target int) bool {
    if root == nil {
        return false
    }
    remaining := target - root.Val

    // Лист: нет детей
    if root.Left == nil && root.Right == nil {
        return remaining == 0
    }
    return hasPathSum(root.Left, remaining) || hasPathSum(root.Right, remaining)
}

// allPathsSum возвращает все пути с нужной суммой (для отладки и понимания).
func allPathsSum(root *TreeNode, target int, path []int, result *[][]int) {
    if root == nil {
        return
    }
    path = append(path, root.Val)
    if root.Left == nil && root.Right == nil && target == root.Val {
        // Нашли путь — копируем (!) слайс, не передаём ссылку
        pathCopy := make([]int, len(path))
        copy(pathCopy, path)
        *result = append(*result, pathCopy)
        return
    }
    allPathsSum(root.Left, target-root.Val, path, result)
    allPathsSum(root.Right, target-root.Val, path, result)
    // path автоматически «откатывается» при возврате (передаётся по значению)
}
```

> 💡 Подсказка: При сборе путей через рекурсию с передачей слайса `path` — обязательно копируйте слайс перед сохранением! Слайс передаётся «по значению» (сам заголовок), но данные разделяются. Если добавить путь без копирования — все сохранённые пути будут указывать на один backing array.

---

## Полезные ссылки

- [Visualgo — Binary Search Tree](https://visualgo.net/en/bst) — анимация BST операций
- [LeetCode — Tree tag](https://leetcode.com/tag/tree/) — задачи на деревья
- [Tree Traversal — Wikipedia](https://en.wikipedia.org/wiki/Tree_traversal) — все виды обходов с примерами
- [NeetCode — Trees playlist](https://www.youtube.com/playlist?list=PLot-Xpze53lcvx3yTpmlKwAL9Web5-5AC) — разборы задач на деревья
- [Go: использование указателей в рекурсии](https://go.dev/blog/slices-intro) — объяснение семантики слайсов

---

## Чекпоинты готовности

- [ ] Обхожу дерево всеми тремя DFS и BFS
- [ ] Пишу поиск и LCA в BST
- [ ] Оцениваю сложность через высоту h и знаю худший случай для вырожденного дерева

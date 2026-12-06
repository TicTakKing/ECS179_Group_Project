class_name DisjointSet extends Resource

var parent : PackedInt32Array = []
var rank : PackedInt32Array = []


func _init(size : int):
	if size < 1:
		return
	
	parent.resize(size)
	rank.resize(size)
	
	for i in range(0, size):
		parent[i] = i
		rank[i] = 0
	
	return


func find(x : int) -> int:
	while x != parent[x]:
		var y := parent[x]
		parent[x] = parent[y]
		x = y
	return x


func union(x : int, y : int):
	x = find(x)
	y = find(y)
	
	if x == y:
		return
	
	if rank[x] < rank[y]:
		parent[x] = y
		return
		
	parent[y] = x
	
	if rank[x] == rank[y]:
		rank[x] += 1
	
	return

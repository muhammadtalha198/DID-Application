package utils

import (
	"net/http"

	"github.com/gin-gonic/gin"
)

// SendSuccess sends a standard success JSON response
func SendSuccess(c *gin.Context, message string, data interface{}) {
	c.JSON(http.StatusOK, gin.H{
		"success": true,
		"message": message,
		"data":    data,
	})
}

// SendError sends a standard error JSON response
func SendError(c *gin.Context, statusCode int, message string) {
	c.JSON(statusCode, gin.H{
		"success": false,
		"message": message,
	})
}
